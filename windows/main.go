// DeskLaunch starts a desktop after a user taps its Android Quick Settings tile.
package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

const bridge = "content://dev.desklaunch.android.bridge"
const workspace = "dev.desklaunch.android/.WorkspaceActivity"

var requestPattern = regexp.MustCompile(`\brequest=([a-f0-9-]{36})\b`)
var displayPattern = regexp.MustCompile(`New display: [^\n]+\(id=([0-9]+)\)`)
var versionPattern = regexp.MustCompile(`scrcpy (\d+)\.(\d+)`)

type config struct {
	adb, engine, mode, device, owner string
	previous                         string
}

type session struct {
	serial, request string
	command         *exec.Cmd
	done            chan error
	needsWorkspace  bool
	started         time.Time
	lastAck         time.Time
	lastBeat        time.Time
	display         string
	log             mutexLog
}

type mutexLog struct {
	sync.Mutex
	lines []string
}

func (l *mutexLog) add(line string) {
	l.Lock()
	defer l.Unlock()
	if len(l.lines) == 100 {
		copy(l.lines, l.lines[1:])
		l.lines = l.lines[:99]
	}
	l.lines = append(l.lines, line)
}

func (l *mutexLog) snapshot() string {
	l.Lock()
	defer l.Unlock()
	return strings.Join(l.lines, "\n")
}

func findTool(name string) string {
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	if application, err := os.Executable(); err == nil {
		local := filepath.Join(filepath.Dir(application), name)
		if info, err := os.Stat(local); err == nil && !info.IsDir() {
			return local
		}
	}
	path, _ := exec.LookPath(name)
	return path
}

func run(tool string, args ...string) string {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, tool, args...)
	output, _ := cmd.CombinedOutput()
	return strings.TrimSpace(string(output))
}

func (c *config) report(message string) {
	if message != c.previous {
		fmt.Println(message)
		c.previous = message
	}
}

func (c *config) call(serial, method, request string) string {
	args := []string{"-s", serial, "shell", "content", "call", "--uri", bridge, "--method", method}
	if request != "" {
		args = append(args, "--arg", request+":"+c.owner)
	}
	return run(c.adb, args...)
}

func wireless(serial string) bool {
	return strings.Contains(serial, ":") || strings.Contains(serial, "._adb-tls-connect")
}

func (c *config) poll() *session {
	output := run(c.adb, "devices", "-l")
	var devices []string
	for _, row := range strings.Split(output, "\n") {
		parts := strings.Fields(row)
		if len(parts) >= 2 && parts[1] == "device" && (c.device == "" || c.device == parts[0]) {
			devices = append(devices, parts[0])
		}
	}
	sort.SliceStable(devices, func(i, j int) bool { return !wireless(devices[i]) && wireless(devices[j]) })
	if len(devices) == 0 {
		c.report("Waiting for an authorized USB or Wi-Fi device.")
		return nil
	}
	found := false
	for _, serial := range devices {
		status := c.call(serial, "status", "")
		found = found || strings.Contains(status, "state=")
		request := requestPattern.FindStringSubmatch(status)
		if len(request) == 2 && strings.Contains(status, "state=pending") {
			if active := c.open(serial, request[1]); active != nil {
				return active
			}
		}
	}
	if found {
		c.report("Ready. Tap DeskLaunch in Android Quick Settings.")
	} else {
		c.report("Connected. Install DeskLaunch on Android.")
	}
	return nil
}

func (c *config) open(serial, request string) *session {
	if !strings.Contains(c.call(serial, "claim", request), "accepted=true") {
		return nil
	}
	api, _ := strconv.Atoi(run(c.adb, "-s", serial, "shell", "getprop", "ro.build.version.sdk"))
	useWorkspace := c.mode == "workspace" || (c.mode == "auto" && api < 37)
	args := []string{"--serial", serial, "--window-title", "DeskLaunch", "--no-audio", "--no-clipboard-autosync",
		"--keyboard=uhid", "--max-fps=60", "--video-bit-rate=6M", "--video-buffer=20"}
	if c.mode != "mirror" {
		args = append(args, "--new-display=1600x900/180")
		if api >= 37 && !useWorkspace {
			args = append(args, "--vd-desktop-mode")
		}
	}
	child := exec.Command(c.engine, args...)
	child.Env = append(os.Environ(), "ADB="+c.adb)
	reader, writer, err := os.Pipe()
	if err != nil {
		c.call(serial, "release", request)
		c.report("Could not create the desktop process output pipe.")
		return nil
	}
	child.Stdout, child.Stderr = writer, writer
	if err = child.Start(); err != nil {
		reader.Close()
		writer.Close()
		c.call(serial, "release", request)
		c.report("The Android window could not start. Check your scrcpy setup.")
		return nil
	}
	writer.Close()
	active := &session{serial: serial, request: request, command: child,
		done: make(chan error, 1), needsWorkspace: useWorkspace, started: time.Now(), lastAck: time.Now()}
	go func() {
		scanner := bufio.NewScanner(reader)
		for scanner.Scan() {
			active.log.add(scanner.Text())
		}
		reader.Close()
	}()
	go func() { active.done <- child.Wait() }()
	c.report("Opening the Android window.")
	return active
}

func (c *config) pollSession(active *session) bool {
	select {
	case err := <-active.done:
		c.call(active.serial, "release", active.request)
		if err != nil {
			c.report("The desktop ended. Check the connection or try Mirror mode.")
		} else {
			c.report("Android window closed.")
		}
		return false
	default:
	}
	if active.display == "" && c.mode != "mirror" {
		match := displayPattern.FindStringSubmatch(active.log.snapshot())
		if len(match) == 2 {
			active.display = match[1]
			if active.needsWorkspace {
				output := run(c.adb, "-s", active.serial, "shell", "am", "start", "--display", active.display, "-n", workspace)
				if strings.Contains(output, "Error") {
					c.report("Display opened. Use the system launcher if available.")
				} else {
					c.report("Android app workspace open.")
				}
			} else {
				c.report("Android desktop open. Tap the tile to close it.")
			}
		} else if time.Since(active.started) > 25*time.Second {
			c.stop(active)
			c.report("Android did not create a desktop display. Try Mirror mode.")
			return false
		}
	}
	if time.Since(active.lastBeat) >= 2*time.Second {
		active.lastBeat = time.Now()
		output := c.call(active.serial, "heartbeat", active.request)
		if strings.Contains(output, "accepted=true") {
			active.lastAck = time.Now()
		} else if strings.Contains(output, "accepted=false") || time.Since(active.lastAck) > 12*time.Second {
			c.stop(active)
			c.report("Desktop closed.")
			return false
		}
	}
	return true
}

func (c *config) stop(active *session) {
	_ = active.command.Process.Kill()
	select {
	case <-active.done:
	case <-time.After(3 * time.Second):
	}
	c.call(active.serial, "release", active.request)
}

func launch() error {
	c := &config{}
	flag.StringVar(&c.adb, "adb", "", "Path to Android Platform Tools")
	flag.StringVar(&c.engine, "scrcpy", "", "Path to scrcpy 5.2 or later")
	flag.StringVar(&c.mode, "mode", "auto", "auto, workspace, or mirror")
	flag.StringVar(&c.device, "device", "", "Listen to a specific ADB device serial")
	flag.Parse()
	if c.mode != "auto" && c.mode != "workspace" && c.mode != "mirror" {
		return errors.New("mode must be auto, workspace, or mirror")
	}
	if c.adb == "" {
		c.adb = findTool("adb")
	}
	if c.engine == "" {
		c.engine = findTool("scrcpy")
	}
	if c.adb == "" || c.engine == "" {
		return errors.New("place DeskLaunch alongside adb and scrcpy, or add them to PATH")
	}
	engineVersion := versionPattern.FindStringSubmatch(run(c.engine, "--version"))
	if len(engineVersion) != 3 {
		return errors.New("could not start scrcpy")
	}
	major, _ := strconv.Atoi(engineVersion[1])
	minor, _ := strconv.Atoi(engineVersion[2])
	if major < 5 || (major == 5 && minor < 2) {
		return errors.New("scrcpy 5.2 or later is required")
	}
	owner := make([]byte, 16)
	if _, err := rand.Read(owner); err != nil {
		return err
	}
	c.owner = hex.EncodeToString(owner)
	ctx, interrupt := signal.NotifyContext(context.Background(), os.Interrupt)
	defer interrupt()
	var active *session
	for {
		select {
		case <-ctx.Done():
			if active != nil {
				c.stop(active)
			}
			return nil
		default:
		}
		delay := 1400 * time.Millisecond
		if active == nil {
			active = c.poll()
		} else {
			if !c.pollSession(active) {
				active = nil
			}
			delay = 700 * time.Millisecond
		}
		select {
		case <-ctx.Done():
		case <-time.After(delay):
		}
	}
}

func main() {
	if err := launch(); err != nil {
		fmt.Fprintln(os.Stderr, "DeskLaunch:", err)
		os.Exit(1)
	}
}

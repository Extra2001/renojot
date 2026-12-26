package core

import (
	"bufio"
	"os"
	"strings"

	"golang.org/x/term"
)

// readTerminalLine reads a password from a real terminal without echo,
// or falls back to a plain line read when input is redirected.
func readTerminalLine(f *os.File) (string, error) {
	if term.IsTerminal(int(f.Fd())) {
		pw, err := term.ReadPassword(int(f.Fd()))
		if err != nil {
			return "", err
		}
		return string(pw), nil
	}
	reader := bufio.NewReader(f)
	line, err := reader.ReadString('\n')
	if err != nil && len(line) == 0 {
		return "", err
	}
	return strings.TrimRight(line, "\r\n"), nil
}

package core

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"strings"

	"golang.org/x/term"
)

// terminalConfirm requires a real interactive terminal. Pipes, redirected stdin,
// environment variables, and config files cannot bypass or answer the prompt.
func terminalConfirm(in io.Reader, errOut io.Writer, title, phrase string, details []string) error {
	f, ok := in.(*os.File)
	if !ok || !term.IsTerminal(int(f.Fd())) {
		return UsageError("confirmation_required",
			fmt.Sprintf("该操作（%s）需要人工在交互式终端确认；当前环境不是交互式终端，已拒绝执行", title))
	}
	fmt.Fprintln(errOut, "该操作需要人工确认：")
	fmt.Fprintln(errOut, "操作: "+title)
	for _, d := range details {
		fmt.Fprintln(errOut, "  - "+d)
	}
	fmt.Fprintf(errOut, "请输入 %s 并按回车确认（输入其他内容取消）: ", phrase)
	reader := bufio.NewReader(f)
	line, err := reader.ReadString('\n')
	if err != nil && strings.TrimSpace(line) == "" {
		fmt.Fprintln(errOut)
		return UsageError("confirmation_denied", "未读取到确认输入，已取消操作")
	}
	fmt.Fprintln(errOut)
	if strings.TrimSpace(line) != phrase {
		return UsageError("confirmation_denied", "确认短语不匹配，已取消操作")
	}
	return nil
}

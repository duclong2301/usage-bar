# UsageBar (Tiếng Việt)

App menu bar nhỏ cho macOS. Ngay cạnh icon Wi-Fi, nó cho biết:

- ổ đĩa còn trống bao nhiêu, và
- hạn mức **Claude**, **ChatGPT (Codex)**, **Gemini** còn lại bao nhiêu, cho từng tài khoản đã đăng nhập trên máy.

Mỗi dịch vụ có một ô riêng trên menu bar, tự xoay vòng qua các số (`5h 66%` → `7d 39%` → …). Bấm vào ô bất kỳ để mở popover tổng quan.

[English](README.md)

<p align="center">
  <img src="docs/images/overview.png" width="368" alt="Popover tổng quan">
</p>

<sub>Ảnh dùng dữ liệu mẫu.</sub>

## Tính năng

- **Ô xoay vòng.** Có ô cho Ổ đĩa, Claude, ChatGPT, Gemini, xếp theo đúng thứ tự đó. Mọi số % là phần **còn lại**, không phải phần đã dùng.
  - Ổ đĩa: `% trống` → `GB trống`
  - Claude / ChatGPT: phiên `5h` và giới hạn tuần `7d` của từng tài khoản
  - Gemini: hạn mức ngày `24h`
  - Rê chuột vào ô thì nó dừng xoay và hiện tooltip đầy đủ.
- **Nhiều tài khoản.** Mỗi tài khoản có nhãn tối đa 4 ký tự (`MAIN`, `WORK`, `PRO`…), hiện cạnh icon. Đổi nhãn ngay trong popover hoặc trong Settings.
- **Cảnh báo.** Ô chuyển màu cam khi còn dưới 20% (chỉnh được) hoặc ổ trống dưới 10%. Popover khi đó hiện banner liệt kê những gì sắp cạn.
- **Mở nhanh app.** Thẻ ổ đĩa có nút **Open** để mở app tự chọn, ví dụ Disk Utility hoặc app dọn ổ của bên thứ ba.
- **Kiểu gộp một ô** cho MacBook có tai thỏ, menu bar chật.

## Build và chạy

Cần macOS 14 trở lên và Xcode hoặc Command Line Tools.

```bash
git clone https://github.com/duclong2301/usage-bar.git
cd usage-bar
./scripts/build-app.sh
open build/UsageBar.app
```

Muốn dùng lâu dài thì chép app vào `/Applications`, rồi bật **Launch at login** trong Settings.

## Số liệu lấy từ đâu

| Ô | Đọc từ | Hỏi tới |
|---|---|---|
| Ổ đĩa | dung lượng volume `/` | (cục bộ) |
| Claude CLI | Keychain `Claude Code-credentials`, do lệnh `claude` ghi | `api.anthropic.com/api/oauth/usage` |
| Claude Desktop *(tự bật)* | token mã hóa trong `config.json` của Claude Desktop, giải mã bằng khóa Keychain `Claude Safe Storage` | `api.anthropic.com/api/oauth/usage` |
| ChatGPT | `~/.codex/auth.json`, do `codex login` ghi | `chatgpt.com/backend-api/wham/usage` |
| Gemini | `~/.gemini/oauth_creds.json` | Code Assist quota (chưa thử với tài khoản thật) |

- **Không tự gia hạn token.** Làm vậy sẽ đụng tới refresh token của CLI. Khi token hết hạn, thẻ báo "Session expired" và vẫn giữ số lần trước kèm giờ lấy. Chạy lại CLI hoặc mở app Claude Desktop một lần là có số mới.
- **Claude Desktop tắt sẵn.** Bật trong *Settings → Accounts*, macOS sẽ hỏi quyền Keychain một lần.
- **Token chỉ đi tới đúng dịch vụ đã cấp nó.** App không lưu bí mật ra đĩa và không gửi số liệu thống kê đi đâu.
- **Endpoint không chính thức.** Đây là các endpoint usage mà chính app/CLI chính thức dùng, chưa có tài liệu công khai nên có thể đổi bất cứ lúc nào. UsageBar không liên kết với Anthropic, OpenAI hay Google.

## Sự cố thường gặp

| Hiện tượng | Cách xử lý |
|---|---|
| Claude CLI báo hết phiên | Chạy `claude` một lần rồi bấm **Retry**. |
| macOS hỏi lại Keychain sau khi build lại | Chữ ký ad hoc đổi mỗi lần build. Chọn **Always Allow**. |
| ChatGPT báo "Not connected" | Chạy `codex login`. |
| Ô bị tai thỏ che mất | Chọn *Settings → Menu bar → Single item*. |

## Dev

`UsageBar --snapshot <thư mục> --demo` vẽ popover và Settings ra file PNG bằng dữ liệu mẫu rồi thoát.

## Giấy phép

[MIT](LICENSE)

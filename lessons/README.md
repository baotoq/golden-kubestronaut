# Bài học

Mỗi cert một file JSON. Cert có bài học thì mục của nó trong `questions/index.json` có thêm `lessons`.

Một bài gồm:

- `id`: không đổi và không dùng lại, vì tiến độ học lưu theo `id`.
- `domain`: phần thi, giống `domain` của câu hỏi.
- `title`, `goal`: tên bài và học xong biết gì.
- `questions`: các câu quiz thuộc bài này. Cert thực hành dùng `labs` thay thế: danh sách `id` lab trong `labs/<cert>.json`.
- `sources`: trang tài liệu gốc.
- `blocks`: nội dung, theo thứ tự hiển thị. Mỗi khối là một trong các loại:

| Loại | Nội dung |
| --- | --- |
| `p` | Đoạn văn |
| `h` | Tiêu đề nhỏ |
| `terms` | Danh sách `[thuật ngữ, giải thích]` |
| `code` | Đoạn code |
| `flow` | Các bước nối bằng mũi tên |
| `note` | Khung "Dễ nhầm" |

Trong chữ chỉ dùng được `` `code` `` và `**đậm**`. Sửa xong chạy `python3 questions/check.py`.

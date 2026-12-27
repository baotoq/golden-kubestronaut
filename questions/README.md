# Bộ câu hỏi luyện thi

Mỗi cert một file JSON. Trang quiz (`index.html`) đọc `index.json` để biết cert nào đã có câu hỏi.

**Chỉ dùng câu tự soạn từ tài liệu chính thức. Không đưa câu hỏi trong đề thi thật vào đây.**

## Một câu hỏi

```json
{
  "id": "otca-001",
  "domain": "api-sdk",
  "level": "medium",
  "question": "Câu hỏi, tiếng Anh",
  "options": ["A", "B", "C", "D"],
  "answer": 2,
  "explanation": "Giải thích ngắn, tiếng Việt",
  "source": "https://opentelemetry.io/docs/..."
}
```

- `id`: không đổi và không dùng lại, vì kết quả làm bài lưu theo `id`.
- `domain`: một `id` trong `domains` của cert đó ở `index.json`.
- `level`: `medium` hoặc `hard`.
- `options`: đúng 4 lựa chọn. Trang quiz tự xáo thứ tự, nên đừng viết "A và B" hay "all of the above".
- `answer`: vị trí đáp án đúng, đếm từ 0.
- `source`: trang tài liệu chứng minh đáp án.

## Thêm câu hoặc thêm cert

1. Thêm câu vào cuối `<cert>.json`.
2. Cert mới: tạo file, rồi thêm `file` và `domains` vào `index.json`.
3. Chạy `python3 questions/check.py`.

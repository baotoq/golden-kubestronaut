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
- `code`: không bắt buộc. Đoạn cấu hình hoặc biến môi trường hiện dưới câu hỏi, xuống dòng bằng `\n`.
- `options`: đúng 4 lựa chọn. Trang quiz tự xáo thứ tự, nên đừng viết "A và B" hay "all of the above".
- `answer`: vị trí đáp án đúng, đếm từ 0.
- `source`: trang tài liệu chứng minh đáp án.

## Thêm câu hoặc thêm cert

1. Thêm câu vào cuối `<cert>.json`.
2. Cert mới: tạo file, rồi thêm `file` và `domains` vào `index.json`.
3. Chạy `python3 questions/check.py`.

## Cert thi thực hành

ICA, CKNE, LFCS và CNPE không có câu trắc nghiệm. Mục của chúng trong `index.json` có `labs` thay cho `file`. Xem [labs/README.md](../labs/README.md).

## Đề thi thử

Câu thi thử nằm riêng ở `exams/<cert>.json`, cùng dạng như trên, `id` dạng `<cert>-m01`. Chúng không trùng với phần luyện, nên điểm thi thử phản ánh đúng sức hơn.

Trong `index.json`, mục `exam` của cert ghi `file`, số phút `minutes` và điểm đậu `pass` (phần trăm). Số câu của đề là số câu trong file, chia theo tỉ lệ các phần thi. Thể lệ lấy từ [hướng dẫn thi trắc nghiệm của Linux Foundation](https://docs.linuxfoundation.org/tc-docs/certification/important-instructions-mc): 60 câu trong 90 phút, riêng CNPA 85 câu trong 120 phút, đậu từ 75%.

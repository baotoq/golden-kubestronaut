# Phòng lab gõ lệnh thật

80 lab tự soạn cho 4 cert thi thực hành: ICA 18, CKNE 19, LFCS 24, CNPE 19. Đề bằng tiếng Anh, có chấm tự động, gợi ý và lời giải.

## Bắt đầu

Máy chỉ cần **Docker** (Docker Desktop, OrbStack hoặc Colima). Mọi công cụ khác nằm sẵn trong phòng lab.

```bash
git clone https://github.com/baotoq/golden-kubestronaut && cd golden-kubestronaut
./lab up ica       # dựng phòng, lần đầu mất vài phút
./lab shell ica    # vào phòng
lab start 1        # mở lab 1
lab check          # chấm
```

| Lệnh trong phòng | Việc |
| --- | --- |
| `lab list` | Danh sách lab, có dấu ✓ là đã đậu |
| `lab start 5` | Mở lab 5, hoặc làm lại từ đầu |
| `lab task` | Xem lại đề |
| `lab check` | Chấm bài |
| `lab hint`, `lab solution` | Gợi ý, lời giải |
| `lab next` | Lab tiếp theo |

Học xong một cert thì xóa cho nhẹ máy: `./lab down ica`. Mỗi lúc chỉ nên mở một phòng.

## Không có máy tính, hoặc dùng iPhone

[Mở GitHub Codespaces](https://codespaces.new/baotoq/golden-kubestronaut?quickstart=1) trong trình duyệt, đợi máy sẵn sàng, rồi chạy cùng các lệnh trên. Tài khoản cá nhân có 120 giờ-CPU miễn phí mỗi tháng, tức 30 giờ với máy 4 CPU. Làm xong nhớ bấm **Stop codespace**.

Màn hình nhỏ gõ lệnh dài rất mỏi, nên iPhone hợp để đọc bài và đề trên trang học. Gõ lệnh thì nên dùng máy tính hoặc iPad có bàn phím.

## Mỗi phòng có gì

| Phòng | Có gì | RAM cho Docker |
| --- | --- | --- |
| ica | Cụm kind 2 node, Istio 1.31 (cùng bản với đề thi) | 6 GB |
| ckne | Cụm kind 3 node, Cilium, Gateway API, Hubble. Lab 11 thêm một cụm nữa | 8 GB |
| lfcs | Hai máy ảo thật: `srv1` Ubuntu 24.04, `srv2` AlmaLinux 9. Vào bằng `ssh srv1` | 5 GB |
| cnpe | Cụm kind 2 node. Argo CD, Kyverno, Prometheus... chỉ cài khi lab cần | 8 GB |

RAM là số ước lượng. Trên Mac, chỉnh ở phần Resources của Docker Desktop.

- **LFCS** dựng lần đầu lâu, vì máy ảo chạy giả lập khi không có KVM: từ vài phút tới khoảng 30 phút. Từ lần sau chỉ vài giây.
- Vào một node của cụm: `node ica-worker`.
- Xem giao diện web từ máy ngoài: trong phòng gõ `kubectl port-forward --address 0.0.0.0 svc/<tên> 8080:80`, rồi mở `localhost:8081` (ica), `8082` (ckne), `8083` (lfcs), `8084` (cnpe).

## Luyện như thi

1. Đọc bài học, rồi làm lab của bài đó, được xem gợi ý.
2. Tuần cuối: chọn 16 lab, làm liền trong 2 giờ, không xem gợi ý.
3. Dùng hai lượt killer.sh đi kèm vé thi. Lượt đầu trước ngày thi một tuần, lượt sau trước 2 ngày.

Chỉ mở tài liệu mà kỳ thi cho phép: ICA là istio.io và kubernetes.io. CKNE là kubernetes.io, tài liệu Cilium và Istio. LFCS là man page. CNPE là kubernetes.io và link có sẵn trong đề. Xem lại trang thi trước ngày thi, vì danh sách có thể đổi.

## Thêm hoặc sửa lab

Mỗi lab là một file `labs/<cert>/NN-ten.sh` có `DOMAIN`, `MINUTES`, `TITLE`, `DOC`, `TASK`, `HINT`, `WHY` và ba hàm:

- `setup`: dựng tình huống.
- `solve`: lời giải, cũng là phần hiện ra ở `lab solution`.
- `check`: chấm bằng kết quả thật, không so từng chữ YAML.

`id` của lab là `<cert>-lab-NN`, không đổi và không dùng lại, vì tiến độ lưu theo `id`. Sửa xong:

```bash
python3 labs/build.py         # tạo lại labs/<cert>.json cho trang học
python3 questions/check.py
lab start N && lab auto && lab check   # tự giải thử, phải ĐẬU
```

**Chỉ dùng đề tự soạn từ tài liệu chính thức. Không đưa đề thi thật vào đây.**

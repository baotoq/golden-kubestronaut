# Kubestronaut → Golden Kubestronaut

**Mục tiêu:** đậu 12 cert từ 28/12/2026 đến 23/03/2027.
**Hạn chót:** 31/03/2027, tức trước tháng 4. Tuần cuối tháng 3 để thi lại nếu rớt.

## Lịch thi

| # | Cert | Ngày thi | Dạng | Ngày ôn | Đậu |
|---|---|---|---|---|---|
| 1 | OTCA (OpenTelemetry) | T7 09/01 | Trắc nghiệm | 28/12 – 08/01 | [ ] |
| 2 | PCA (Prometheus) | T7 16/01 | Trắc nghiệm | 10/01 – 15/01 | [ ] |
| 3 | CGOA (GitOps) | T4 20/01 | Trắc nghiệm | 17/01 – 19/01 | [ ] |
| 4 | CAPA (Argo) | T3 26/01 | Trắc nghiệm | 21/01 – 25/01 | [ ] |
| 5 | CNPA (Platform Associate) | T7 30/01 | Trắc nghiệm | 27/01 – 29/01 | [ ] |
| | Nghỉ Tết | 04/02 – 10/02 | | | |
| 6 | KCA (Kyverno) | CN 14/02 | Trắc nghiệm | 31/01 – 03/02 và 11/02 – 13/02 | [ ] |
| 7 | CBA (Backstage) | T6 19/02 | Trắc nghiệm | 15/02 – 18/02 | [ ] |
| 8 | CCA (Cilium) | T5 25/02 | Trắc nghiệm | 20/02 – 24/02 | [ ] |
| 9 | ICA (Istio) | T4 03/03 | **Thực hành** | 26/02 – 02/03 | [ ] |
| 10 | CKNE (Kubernetes Network) | T4 10/03 | **Thực hành** | 04/03 – 09/03 | [ ] |
| 11 | LFCS (Linux) | T3 16/03 | **Thực hành** | 11/03 – 15/03 | [ ] |
| 12 | CNPE (Platform Engineer) | T3 23/03 | **Thực hành** | 17/03 – 22/03 | [ ] |
| | Thi lại nếu rớt | 24/03 – 31/03 | | | |

**Thời gian cần (ước lượng):** 1–2 giờ ngày thường, 3–4 giờ ngày cuối tuần. Tháng 3 có 4 bài thực hành nên cần nhiều hơn.

## Vì sao xếp thứ tự này

- Từ 15/02/2027, Golden bắt buộc có **CKNE**, nên tổng là 12 cert.
- OTCA và PCA đi trước, rồi tới CGOA và CAPA.
- CNPA ngay sau GitOps và Argo vì trùng kiến thức.
- CKNE ngay sau Cilium và Istio vì trùng phần network, Gateway API và mã hóa traffic.
- CNPE cuối cùng vì gom lại GitOps, observability và policy đã học.
- Từ 15/02 luyện thêm 20 phút lệnh Linux mỗi ngày cho CKNE và LFCS.

## Mỗi cert học theo 3 bước

1. **Đọc:** đi hết các mục trong [topics.md](topics.md), ưu tiên phần có % cao.
2. **Làm:** làm lab. Bốn cert thực hành đã có sẵn trong [labs/](labs/).
3. **Thử:** làm đề thử. Trên 85% thì thi; dưới 75% thì dời 1–2 ngày.

## Luyện câu hỏi

- [questions/](questions/): bộ câu hỏi tự soạn, mỗi cert một file.
- [lessons/](lessons/): bài học ngắn, học trước khi làm câu hỏi hoặc lab. Có đủ cho 12 cert.
- [exams/](exams/): đề thi thử có bấm giờ, câu riêng không trùng phần luyện. Có đủ cho 8 cert trắc nghiệm.
- [labs/](labs/): phòng lab gõ lệnh thật cho 4 cert thực hành (ICA, CKNE, LFCS, CNPE), 80 lab có chấm tự động. Chỉ cần Docker, hoặc mở bằng GitHub Codespaces.
- [index.html](index.html): trang học, quiz bấm chọn và đề lab, đọc từ các thư mục trên. Chạy thử: `python3 -m http.server`.

## Làm ngay hôm nay

- [ ] Kiểm tra 5 cert Kubestronaut (KCNA, KCSA, CKA, CKAD, CKS) còn hạn đến ít nhất giữa tháng 4/2027. Tất cả phải còn hạn cùng lúc.
- [ ] Tìm 5 coupon giảm 50% của Kubestronaut **trước khi mua**.
- [ ] Mua và đặt lịch OTCA (09/01) và PCA (16/01).
- [ ] Đặt sớm ICA, CKNE, LFCS, CNPE.

## Chi phí

| Cách mua | Giá |
|---|---|
| Upgrade bundle (12 cert, có cả CKNE) | $2,995 |
| Mua lẻ 12 cert (9 cert $250, 3 cert $445) | $3,585 |
| Mua lẻ 12 cert, dùng 5 coupon 50% cho 3 cert $445 và 2 cert $250 | khoảng $2,670 |

Kiểm tra điều kiện coupon trước khi tính theo giá này.

## Lưu ý

- Mỗi lần mua được **1 lần thi lại**, trong 12 tháng.
- CNCF xét danh hiệu đầu mỗi tuần, nên danh hiệu có thể tới vào đầu tháng 4 nếu phải thi lại cuối tháng 3.
- PSI bảo trì 16:00–21:00 UTC ngày 31/01: không đặt hay đổi lịch thi được.
- CNCF có thể thêm cert mới. Kiểm tra lại danh sách bắt buộc vào đầu tháng 3.

## Nguồn (xem 27/12/2026)

- [Danh sách cert bắt buộc](https://training.linuxfoundation.org/resources/kubestronaut-program/)
- [FAQ của CNCF](https://www.cncf.io/training/kubestronaut/kubestronaut-faq/)
- [Upgrade bundle](https://training.linuxfoundation.org/certification/kubestronaut-to-golden-kubestronaut-upgrade-bundle/)
- [Chính sách thi lại](https://training.linuxfoundation.org/about/policies/certification-exam-retake-policy/)
- [Lịch bảo trì](https://trainingstatus.linuxfoundation.org/)

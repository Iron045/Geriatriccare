# Geriatric Care

Ứng dụng Android hỗ trợ Người cao tuổi, Người thân và Người chăm sóc phối hợp theo dõi huyết áp, nhắc thuốc, xử lý SOS và quản lý lịch khám.

- [Báo cáo và đặc tả 16 use case](docs/2251172499_NguyenBaThanh_DATN_Hoan_thien_UC14.docx)
- [Biểu đồ hoạt động và tuần tự](docs/drawio/GeriatricCare_BieuDo_HoatDong_TuanTu_DaSua.drawio)
- [Biểu đồ lớp](docs/drawio/bieu_do_lop_geriatric_care.drawio)

## Chạy máy chủ Node

Trong thư mục `otp_server`, cấu hình `.env` theo `.env.example` và đặt tệp tài khoản dịch vụ Firebase theo đường dẫn cấu hình. Tài khoản dịch vụ phải thuộc cùng dự án Firebase với ứng dụng. Sau khi đổi `.env`, khởi động lại Node để nạp cấu hình mới.

```powershell
cd otp_server
npm ci
npm start
```

Mở cửa sổ PowerShell khác để kiểm tra máy chủ. Nếu đã đổi `PORT`, dùng cổng tương ứng.

```powershell
Invoke-RestMethod http://localhost:3000/health
```

## Chạy ứng dụng Android

Từ thư mục gốc, dùng địa chỉ IPv4 của máy chạy Node nếu dùng điện thoại thật trên cùng mạng Wi-Fi. Máy ảo Android Studio dùng `10.0.2.2` để gọi máy chạy máy ảo. Địa chỉ này được đưa vào ứng dụng khi build, nên cần chạy lại lệnh khi đổi địa chỉ.

```powershell
flutter pub get
flutter run "--dart-define=OTP_SERVER_URL=http://<IP-may-chay-Node>:3000"
```

Khi chạy Flutter trên Chrome từ cùng máy với Node.js, có thể dùng `flutter run -d chrome`. Bản Web qua HTTP mặc định dùng tên máy trong địa chỉ trình duyệt và cổng 3000. Nếu Node.js chạy ở máy hoặc cổng khác, truyền địa chỉ qua `OTP_SERVER_URL`.

Cấu hình trên được dùng chung cho mã xác nhận, tài liệu khám và quản lý người chăm sóc. Có thể mở `http://<IP-may-chay-Node>:3000/health` trên trình duyệt điện thoại để kiểm tra đường truyền trước khi thử chức năng gửi mã. Khi `/health` phản hồi nhưng email vẫn lỗi, kiểm tra phản hồi trên ứng dụng và log SMTP trong cửa sổ Node.

Người cao tuổi có thể thêm và ngừng lịch thuốc của mình. Người thân và Người chăm sóc có thể thực hiện hai thao tác này cho Người cao tuổi có liên kết đang hiệu lực. Khi ngừng lịch, nhật ký đã ghi vẫn được lưu. Để áp dụng quy tắc này, triển khai `firestore.rules` từ thư mục gốc vào đúng dự án Firebase mà ứng dụng đang dùng.

Khi kiểm thử **Thêm lịch khám**, dùng bộ quy tắc hiện tại để lưu được cả lịch chưa phân công và lịch có người đưa đi. Bộ quy tắc cũ yêu cầu chọn người phụ trách ngay khi tạo lịch.

```powershell
firebase deploy --only firestore:rules --project "<firebase-project-id>"
```

## Kiểm thử

```powershell
flutter test --no-pub
node --test otp_server/caregiver_management.test.js functions/test/sos_status_notifications.test.js
```

Các kịch bản nghiệm thu tích hợp trong Bảng 4.5 của báo cáo dùng tài khoản thử nghiệm của từng vai trò và thiết bị Android kết nối với Firebase đã cấu hình.

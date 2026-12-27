import 'package:flutter/material.dart';
import '../theme/smartstay_theme.dart';

/// Một bước thao tác trong bảng hướng dẫn ngữ cảnh của từng trang.
class SmartStayGuideStep {
  final String title;
  final String description;
  final String? cue;

  const SmartStayGuideStep({
    required this.title,
    required this.description,
    this.cue,
  });
}

/// Nội dung hướng dẫn sử dụng theo đúng màn hình, tab và vai trò người dùng.
class SmartStayPageGuideData {
  final String id;
  final String title;
  final String roleLabel;
  final String goal;
  final List<SmartStayGuideStep> steps;
  final String tip;

  const SmartStayPageGuideData({
    required this.id,
    required this.title,
    required this.roleLabel,
    required this.goal,
    required this.steps,
    required this.tip,
  });
}

/// Danh mục hướng dẫn từng bước cho toàn bộ màn hình Flutter (Admin, Kỹ thuật, Cư dân, Chưa có phòng).
class SmartStayPageGuideCatalog {
  SmartStayPageGuideCatalog._();

  static SmartStayPageGuideData resolve({
    required bool isAdmin,
    required bool isTechnician,
    required bool hasAssignedRoom,
    required int screenIndex,
    int residentServiceTab = 0,
    String? roomCode,
  }) {
    if (isAdmin) {
      return _resolveAdminGuide(screenIndex);
    }
    if (isTechnician) {
      return _resolveTechnicianGuide(screenIndex);
    }
    if (!hasAssignedRoom) {
      return _resolveRoomlessGuide(screenIndex);
    }
    return _resolveResidentGuide(
      screenIndex,
      residentServiceTab: residentServiceTab,
      roomCode: roomCode,
    );
  }

  static SmartStayPageGuideData _resolveAdminGuide(int screenIndex) {
    const role = 'Quản trị viên / Quản lý';
    switch (screenIndex) {
      case 0:
        return const SmartStayPageGuideData(
          id: 'admin_dashboard',
          title: 'Tổng quan điều hành',
          roleLabel: role,
          goal:
              'Theo dõi tức thời tỷ lệ lấp đầy, doanh thu thực thu, công nợ hóa đơn và danh sách sự cố cần xử lý.',
          steps: [
            SmartStayGuideStep(
              title: 'Đọc nhanh 4 chỉ số vận hành cốt lõi',
              description:
                  'Kiểm tra 4 thẻ KPI trên cùng để nắm tỷ lệ lấp đầy, doanh thu kỳ hiện tại, số hóa đơn chưa thu và số sự cố đang mở.',
              cue: 'Đồng bộ trực tiếp với Supabase PostgreSQL',
            ),
            SmartStayGuideStep(
              title: 'Xem xu hướng doanh thu và cơ cấu nguồn thu',
              description:
                  'Quan sát biểu đồ theo kỳ và tỷ trọng tiền phòng, điện nước, dịch vụ để phát hiện sớm kỳ sụt giảm hoặc công nợ tăng.',
              cue: 'Nhấn nút Làm mới trên thanh trên cùng để cập nhật tức thời',
            ),
            SmartStayGuideStep(
              title: 'Chuyển nhanh sang phân hệ cần xử lý',
              description:
                  'Mở thanh danh mục bên trái hoặc ngăn AI Copilot góc phải để hỏi tóm tắt vận hành và đi thẳng tới Hóa đơn hoặc Kanban.',
              cue: 'AI Copilot tự nhận biết trang bạn đang mở',
            ),
          ],
          tip:
              'Mọi số liệu tổng quan được đối chiếu trực tiếp với phân hệ Hóa đơn và Sự cố Kanban, giúp bạn kiểm tra nhanh trước cuộc họp vận hành.',
        );

      case 1:
        return const SmartStayPageGuideData(
          id: 'admin_rooms',
          title: 'Sơ đồ phòng',
          roleLabel: role,
          goal:
              'Quản lý trực quan toàn bộ phòng theo tầng, trạng thái thuê, giá niêm yết và vị trí giường ở ghép.',
          steps: [
            SmartStayGuideStep(
              title: 'Lọc theo tòa nhà hoặc trạng thái phòng',
              description:
                  'Sử dụng các thẻ lọc Trống, Đang ở, Ở ghép còn chỗ hoặc Bảo trì để khoanh vùng nhanh danh sách phòng cần kiểm tra.',
              cue: 'Phân nhóm theo từng tầng rõ ràng',
            ),
            SmartStayGuideStep(
              title: 'Mở thẻ phòng để xem chi tiết & cư dân',
              description:
                  'Chạm vào một ô phòng để xem danh sách người đang ở, vị trí giường, hợp đồng và các tiện nghi hiện có.',
              cue: 'Hỗ trợ cả phòng thuê nguyên căn và ở ghép',
            ),
            SmartStayGuideStep(
              title: 'Cập nhật trạng thái hoặc giá thuê phòng',
              description:
                  'Thực hiện thay đổi trạng thái bảo trì hoặc điều chỉnh giá ngay trong khung chi tiết để đồng bộ lên cổng đặt phòng.',
              cue: 'Tự động đồng bộ sang mục Đăng phòng',
            ),
          ],
          tip:
              'Khi cần mở cho thuê công khai hoặc gắn Video Tour cho phòng trống, chuyển sang mục Đăng phòng & Video Tour ở thanh bên.',
        );

      case 2:
        return const SmartStayPageGuideData(
          id: 'admin_kanban',
          title: 'Sự cố Kanban',
          roleLabel: role,
          goal:
              'Điều phối phiếu báo hỏng từ lúc cư dân gửi đến khi kỹ thuật viên hoàn tất sửa chữa đúng hạn SLA.',
          steps: [
            SmartStayGuideStep(
              title: 'Ưu tiên phiếu mới và phiếu khẩn cấp',
              description:
                  'Kiểm tra cột Chờ xử lý trước, đặc biệt các phiếu gắn nhãn Khẩn cấp hoặc sắp quá hạn phản hồi.',
              cue: 'Các cột: Chờ xử lý -> Đang sửa -> Hoàn thành',
            ),
            SmartStayGuideStep(
              title: 'Tiếp nhận và phân công kỹ thuật viên',
              description:
                  'Mở phiếu để xem ảnh hiện trường, chọn đúng kỹ thuật viên phụ trách và chuyển trạng thái sang Đang sửa.',
              cue: 'Kỹ thuật viên nhận được ngay trên giao diện của họ',
            ),
            SmartStayGuideStep(
              title: 'Trao đổi và nghiệm thu hoàn thành',
              description:
                  'Gửi bình luận cập nhật tiến độ ngay trong phiếu để cư dân theo dõi đồng bộ 2 chiều, sau đó đóng phiếu khi đã khắc phục.',
              cue: 'Thông báo cập nhật tự động đến đúng phòng báo hỏng',
            ),
          ],
          tip:
              'Bạn có thể mở AI Copilot ở góc phải trên để lọc nhanh các phiếu đang quá hạn SLA hoặc đề xuất phân công kỹ thuật viên.',
        );

      case 3:
        return const SmartStayPageGuideData(
          id: 'admin_iot',
          title: 'Khóa IoT',
          roleLabel: role,
          goal:
              'Giám sát trạng thái khóa cửa thông minh, mức pin thiết bị và thực hiện mở khóa từ xa an toàn.',
          steps: [
            SmartStayGuideStep(
              title: 'Kiểm tra trạng thái kết nối và pin khóa',
              description:
                  'Rà soát các phòng đang trực tuyến, ngoại tuyến hoặc cảnh báo pin yếu để lên lịch thay pin chủ động.',
              cue: 'Trạng thái hiển thị theo từng mã phòng',
            ),
            SmartStayGuideStep(
              title: 'Mở khóa từ xa bằng thao tác kéo xác nhận',
              description:
                  'Khi hỗ trợ cư dân quên thẻ hoặc khách đã xác minh, dùng thanh Kéo để mở khóa nhằm tránh chạm nhầm.',
              cue: 'Bắt buộc kéo hết hành trình để xác thực lệnh mở',
            ),
            SmartStayGuideStep(
              title: 'Theo dõi nhật ký đóng mở cửa',
              description:
                  'Kiểm tra lịch sử ra vào gần nhất để đối chiếu khi có yêu cầu xác minh an ninh từ cư dân hoặc bảo vệ.',
              cue: 'Mọi lệnh điều khiển từ xa đều được lưu vết',
            ),
          ],
          tip:
              'Chỉ mở khóa từ xa sau khi đã xác nhận đúng danh tính cư dân hoặc phiếu vé khách hợp lệ để bảo đảm an toàn khu lưu trú.',
        );

      case 4:
        return const SmartStayPageGuideData(
          id: 'admin_finance',
          title: 'Tài chính & VietQR',
          roleLabel: role,
          goal:
              'Quản lý hóa đơn hàng tháng, đối soát giao dịch chuyển khoản VietQR và xử lý công nợ quá hạn.',
          steps: [
            SmartStayGuideStep(
              title: 'Lọc hóa đơn theo trạng thái thanh toán',
              description:
                  'Dùng các nút lọc Chờ đối soát, Chưa thanh toán, Quá hạn hoặc Đã thanh toán để tập trung vào nhóm cần xử lý.',
              cue: 'Ưu tiên kiểm tra nhóm Chờ đối soát và Quá hạn',
            ),
            SmartStayGuideStep(
              title: 'Kiểm tra chi tiết bậc thang điện nước và QR',
              description:
                  'Mở từng hóa đơn để đối chiếu tiền phòng, chỉ số điện nước, phí dịch vụ và xem mã VietQR tự động điền số tiền.',
              cue: 'Mã QR chuẩn NAPAS 247 chống nhập sai nội dung',
            ),
            SmartStayGuideStep(
              title: 'Xác nhận đã thu hoặc gửi nhắc thanh toán',
              description:
                  'Sau khi đối chiếu tiền về tài khoản ngân hàng, xác nhận thanh toán để cập nhật trạng thái đồng bộ về máy cư dân.',
              cue: 'Cập nhật tức thì lên báo cáo Doanh thu tổng quan',
            ),
          ],
          tip:
              'Nếu cần thay đổi số tài khoản hoặc ngân hàng nhận VietQR, Admin truy cập mục Cấu hình hệ thống.',
        );

      case 5:
        return const SmartStayPageGuideData(
          id: 'admin_contracts',
          title: 'Hợp đồng & Cư dân',
          roleLabel: role,
          goal:
              'Tra cứu hồ sơ cư dân, thời hạn hợp đồng thuê, tiền đặt cọc và theo dõi hợp đồng sắp hết hạn.',
          steps: [
            SmartStayGuideStep(
              title: 'Tìm kiếm nhanh theo mã hợp đồng hoặc tên cư dân',
              description:
                  'Nhập tên, số điện thoại hoặc mã phòng vào ô tìm kiếm để truy xuất nhanh thông tin lưu trú.',
              cue: 'Hỗ trợ lọc hợp đồng đang hiệu lực hoặc sắp hết hạn',
            ),
            SmartStayGuideStep(
              title: 'Kiểm tra tiền cọc và danh sách người ở',
              description:
                  'Mở chi tiết hợp đồng để xem ngày bắt đầu, ngày kết thúc, tiền cọc và các thành viên ở ghép cùng phòng.',
              cue: 'Đối chiếu khớp với Sơ đồ phòng',
            ),
            SmartStayGuideStep(
              title: 'Chuẩn bị gia hạn hoặc quyết toán trả phòng',
              description:
                  'Rà soát trước công nợ hóa đơn và tài sản bàn giao trước khi xác nhận gia hạn hoặc thanh lý hợp đồng.',
              cue: 'Luôn chốt chỉ số điện nước kỳ cuối trước khi tất toán',
            ),
          ],
          tip:
              'Kiểm tra định kỳ nhóm hợp đồng còn dưới 30 ngày để chủ động liên hệ gia hạn hoặc đăng tìm khách thuê mới.',
        );

      case 6:
        return const SmartStayPageGuideData(
          id: 'admin_community',
          title: 'Thông báo & Sự kiện',
          roleLabel: role,
          goal:
              'Phát thông báo vận hành đến đúng phạm vi tòa nhà và quản lý các sự kiện cộng đồng cư dân.',
          steps: [
            SmartStayGuideStep(
              title: 'Chọn đúng loại và phạm vi bản tin',
              description:
                  'Phân biệt rõ thông báo Toàn hệ thống, Theo tòa nhà hoặc Cá nhân để cư dân không bị nhận tin sai phạm vi.',
              cue: 'Tin cá nhân chỉ hiển thị cho đúng tài khoản nhận',
            ),
            SmartStayGuideStep(
              title: 'Soạn tiêu đề ngắn gọn, nêu rõ thời gian hiệu lực',
              description:
                  'Với lịch cắt điện nước hoặc bảo trì thang máy, ghi rõ khung giờ bắt đầu, kết thúc và đầu mối liên hệ.',
              cue: 'Bản tin đồng bộ ngay lên Bảng tin cư dân',
            ),
            SmartStayGuideStep(
              title: 'Theo dõi danh sách sự kiện và lượt tham gia',
              description:
                  'Chuyển qua mục sự kiện để xem số lượng cư dân đã đăng ký và cập nhật nội dung khi có thay đổi.',
              cue: 'Kiểm tra lại lịch sử bản tin đã đăng ngay bên dưới',
            ),
          ],
          tip:
              'Tránh gửi quá nhiều thông báo toàn hệ thống trong cùng một ngày để cư dân không bỏ lỡ các thông báo khẩn cấp.',
        );

      case 7:
        return const SmartStayPageGuideData(
          id: 'admin_config',
          title: 'Cấu hình hệ thống',
          roleLabel: role,
          goal:
              'Thiết lập thông tin tòa nhà, đơn giá điện nước, tài khoản ngân hàng VietQR và kiểm tra sức khỏe máy chủ.',
          steps: [
            SmartStayGuideStep(
              title: 'Cập nhật thông tin vận hành và hotline',
              description:
                  'Điều chỉnh tên đơn vị vận hành, số hotline hỗ trợ và quy định hiển thị trên cổng cư dân.',
              cue: 'Áp dụng ngay sau khi bấm Lưu cấu hình',
            ),
            SmartStayGuideStep(
              title: 'Kiểm tra biểu giá điện nước & tài khoản VietQR',
              description:
                  'Đảm bảo số tài khoản, mã ngân hàng và đơn giá dịch vụ chính xác trước kỳ chốt hóa đơn hàng tháng.',
              cue: 'Hóa đơn mới sẽ tự áp dụng cấu hình này',
            ),
            SmartStayGuideStep(
              title: 'Kiểm tra trạng thái kết nối hạ tầng',
              description:
                  'Chạy kiểm tra kết nối PostgreSQL, Storage, SignalR và Gemini AI để chắc chắn mọi dịch vụ đều trực tuyến.',
              cue: 'Khóa API bảo mật luôn được ẩn khỏi giao diện',
            ),
          ],
          tip:
              'Mọi thay đổi về tài khoản ngân hàng VietQR cần kiểm tra lại bằng cách mở thử 1 mã QR hóa đơn ngay sau khi lưu.',
        );

      case 8:
        return const SmartStayPageGuideData(
          id: 'admin_ai',
          title: 'Trợ lý SmartStay AI',
          roleLabel: role,
          goal:
              'Hỏi đáp dữ liệu vận hành bằng ngôn ngữ tự nhiên, phân tích công nợ, sự cố và nhận đề xuất xử lý.',
          steps: [
            SmartStayGuideStep(
              title: 'Chọn câu hỏi gợi ý hoặc nhập câu hỏi trực tiếp',
              description:
                  'Chạm vào các chip gợi ý có sẵn hoặc đặt câu hỏi về doanh thu, phòng trống, công nợ hóa đơn và sự cố.',
              cue: 'Dữ liệu được đối chiếu trực tiếp từ cơ sở dữ liệu',
            ),
            SmartStayGuideStep(
              title: 'Gõ ký tự @ để gắn nhanh đối tượng cần tra cứu',
              description:
                  'Dùng thẻ như @P.305, @SuCo hoặc @HoaDon để trợ lý tập trung chính xác vào phòng hoặc phân hệ bạn muốn xem.',
              cue: 'Hệ thống từ chối bịa dữ liệu nếu mã phòng không tồn tại',
            ),
            SmartStayGuideStep(
              title: 'Chọn chế độ trả lời và luôn kiểm duyệt thao tác ghi',
              description:
                  'Chuyển giữa Tự động, Phân tích sâu hoặc Tóm tắt nhanh tùy nhu cầu. Mọi đề xuất thao tác ghi đều cần bạn xác nhận.',
              cue: 'Trạng thái Gemini Online hiển thị ở đầu màn hình',
            ),
          ],
          tip:
              'Ngoài trang toàn màn hình này, bạn có thể bấm nút AI Copilot trên thanh trên cùng ở bất kỳ trang nào để hỏi theo ngữ cảnh ngay lập tức.',
        );

      case 9:
        return const SmartStayPageGuideData(
          id: 'admin_discovery',
          title: 'Khám phá phòng trống',
          roleLabel: role,
          goal:
              'Xem trước giao diện niêm yết phòng và Video Tour đúng như góc nhìn của khách thuê và cư dân.',
          steps: [
            SmartStayGuideStep(
              title: 'Kiểm tra bộ lọc tầng, loại phòng và khoảng giá',
              description:
                  'Thử lọc phòng trống và giường ở ghép để chắc chắn thông tin giá thuê và mô tả hiển thị đầy đủ, không sai lệch.',
              cue: 'Hiển thị các phòng đang bật chế độ Mở cho thuê',
            ),
            SmartStayGuideStep(
              title: 'Mở chi tiết phòng và xem thử Video Tour',
              description:
                  'Kiểm tra hình ảnh thực tế, tiện ích đi kèm và video giới thiệu phòng trước khi tư vấn cho khách thuê.',
              cue: 'Đảm bảo ảnh và video tải mượt trên cả web và di động',
            ),
          ],
          tip:
              'Để chỉnh sửa bài đăng, bật/tắt mở thuê hoặc duyệt yêu cầu đặt phòng của khách, sử dụng mục Đăng phòng & Video Tour.',
        );

      case 10:
      default:
        return const SmartStayPageGuideData(
          id: 'admin_publishing',
          title: 'Đăng phòng & Video Tour',
          roleLabel: role,
          goal:
              'Quản lý tin đăng cho thuê phòng trống, cập nhật ảnh/Video Tour và duyệt phiếu đăng ký từ cư dân mới.',
          steps: [
            SmartStayGuideStep(
              title: 'Bật mở cho thuê và cập nhật hình ảnh thực tế',
              description:
                  'Chọn phòng cần tuyển khách, cập nhật giá thuê, mô tả nổi bật, ảnh không gian và Video Tour ngắn.',
              cue: 'Bật công tắc Mở cho thuê để hiển thị ngay cho khách',
            ),
            SmartStayGuideStep(
              title: 'Theo dõi phiếu đăng ký thuê phòng chờ duyệt',
              description:
                  'Chuyển sang danh sách yêu cầu đặt phòng để xem thông tin liên hệ, thời gian dự kiến dọn vào và loại yêu cầu.',
              cue: 'Cập nhật đồng bộ khi khách gửi phiếu từ ứng dụng',
            ),
            SmartStayGuideStep(
              title: 'Gọi tư vấn và duyệt hoặc từ chối có lý do',
              description:
                  'Xác nhận thông tin với khách, sau đó bấm Duyệt để giữ phòng/tạo hợp đồng hoặc Từ chối kèm lý do minh bạch.',
              cue: 'Khách nhận được thông báo trạng thái phiếu ngay lập tức',
            ),
          ],
          tip:
              'Thay đổi giá thuê hoặc trạng thái tại đây sẽ tự động đồng bộ về Sơ đồ phòng để tránh lệch dữ liệu.',
        );
    }
  }

  static SmartStayPageGuideData _resolveTechnicianGuide(int screenIndex) {
    const role = 'Kỹ thuật viên';
    switch (screenIndex) {
      case 0:
        return const SmartStayPageGuideData(
          id: 'tech_kanban',
          title: 'Sự cố Kanban (Kỹ thuật)',
          roleLabel: role,
          goal:
              'Nhận việc, kiểm tra hiện trường sửa chữa và cập nhật tiến độ hoàn thành theo từng phiếu sự cố được giao.',
          steps: [
            SmartStayGuideStep(
              title: 'Kiểm tra phiếu mới và phiếu được phân công',
              description:
                  'Ưu tiên xử lý các phiếu mức Khẩn cấp tại cột Chờ xử lý hoặc Đang sửa để không vượt hạn SLA.',
              cue: 'Mỗi thẻ hiển thị rõ mã phiếu, mã phòng và hạng mục hỏng',
            ),
            SmartStayGuideStep(
              title: 'Mở chi tiết để xem ảnh và mô tả từ cư dân',
              description:
                  'Chạm vào thẻ sự cố để chuẩn bị đúng dụng cụ và vật tư trước khi đến phòng kiểm tra.',
              cue: 'Có thể nhắn trao đổi trực tiếp ngay trong phần bình luận',
            ),
            SmartStayGuideStep(
              title: 'Cập nhật trạng thái sau khi khắc phục xong',
              description:
                  'Chuyển phiếu sang Đang sửa khi bắt đầu thao tác và Hoàn thành ngay khi đã nghiệm thu với cư dân.',
              cue: 'Trạng thái đồng bộ ngay lên bảng điều khiển Ban Quản lý',
            ),
          ],
          tip:
              'Luôn để lại một ghi chú ngắn về linh kiện đã thay hoặc cách khắc phục trong bình luận để dễ tra cứu bảo hành về sau.',
        );

      case 1:
        return const SmartStayPageGuideData(
          id: 'tech_devices',
          title: 'Thiết bị theo phòng (Chỉ xem)',
          roleLabel: role,
          goal:
              'Tra cứu nhanh vị trí phòng, tình trạng vận hành và thiết bị bàn giao phục vụ bảo trì.',
          steps: [
            SmartStayGuideStep(
              title: 'Lọc nhanh theo tầng hoặc trạng thái phòng',
              description:
                  'Dùng bộ lọc phía trên để tìm phòng đang bảo trì hoặc tra cứu phòng vừa gửi báo hỏng.',
              cue: 'Chế độ Kỹ thuật viên: chỉ xem thông tin kỹ thuật',
            ),
            SmartStayGuideStep(
              title: 'Xem danh mục thiết bị trong từng phòng',
              description:
                  'Chạm vào ô phòng để kiểm tra danh sách thiết bị và ghi chú kỹ thuật trước khi đi kiểm tra hiện trường.',
              cue: 'Thông tin giá thuê và tài chính được ẩn theo phân quyền',
            ),
          ],
          tip:
              'Khi cần thay đổi trạng thái phòng sang Bảo trì dài hạn, hãy báo Ban Quản lý qua bình luận trên phiếu sự cố.',
        );

      case 2:
        return const SmartStayPageGuideData(
          id: 'tech_community',
          title: 'Thông báo & Nội quy',
          roleLabel: role,
          goal:
              'Nắm lịch bảo trì tòa nhà, thông báo cắt điện nước và quy trình an toàn kỹ thuật.',
          steps: [
            SmartStayGuideStep(
              title: 'Theo dõi thông báo vận hành mới nhất',
              description:
                  'Đọc các thông báo bảo trì định kỳ, lịch cắt điện nước và hướng dẫn phối hợp từ Ban Quản lý.',
              cue: 'Chỉ hiển thị thông báo chung và thông báo dành riêng cho bạn',
            ),
            SmartStayGuideStep(
              title: 'Đối chiếu nội quy khi làm việc tại phòng cư dân',
              description:
                  'Tuân thủ khung giờ sửa chữa gây ồn và quy định thông báo trước khi vào phòng cư dân.',
              cue: 'Dùng thanh tìm kiếm để lọc nhanh thông báo cũ',
            ),
          ],
          tip:
              'Kiểm tra mục Thông báo đầu mỗi ca làm việc để không bỏ sót lịch bảo trì khẩn cấp của tòa nhà.',
        );

      case 3:
      default:
        return const SmartStayPageGuideData(
          id: 'tech_ai',
          title: 'Trợ lý SmartStay (Kỹ thuật)',
          roleLabel: role,
          goal:
              'Tra cứu nhanh danh sách sự cố đang mở, kiểm tra phiếu sắp quá hạn và gợi ý quy trình xử lý kỹ thuật.',
          steps: [
            SmartStayGuideStep(
              title: 'Hỏi nhanh danh sách sự cố cần ưu tiên',
              description:
                  'Dùng chip gợi ý hoặc nhập câu hỏi như "Sự cố nào sắp quá hạn SLA?" để nhận danh sách tổng hợp ngay.',
              cue: 'Chỉ truy cập phạm vi dữ liệu kỹ thuật được cấp phép',
            ),
            SmartStayGuideStep(
              title: 'Gắn thẻ @SuCo hoặc mã phòng để hỏi chi tiết',
              description:
                  'Gõ @ trong ô nhập để chọn nhanh đối tượng kỹ thuật cần tóm tắt lịch sử hỏng hóc.',
              cue: 'Trợ lý không hiển thị dữ liệu doanh thu hay công nợ',
            ),
          ],
          tip:
              'Bạn có thể chuyển sang chế độ Tóm tắt nhanh ở góc ô nhập khi đang đứng tại hiện trường cần xem thông tin gọn.',
        );
    }
  }

  static SmartStayPageGuideData _resolveRoomlessGuide(int screenIndex) {
    const role = 'Cư dân mới (Chưa có phòng)';
    switch (screenIndex) {
      case 7:
        return const SmartStayPageGuideData(
          id: 'roomless_discovery',
          title: 'Khám phá & Thuê phòng',
          roleLabel: role,
          goal:
              'Tìm phòng trống hoặc giường ở ghép phù hợp ngân sách, xem Video Tour và gửi phiếu đăng ký thuê trực tuyến.',
          steps: [
            SmartStayGuideStep(
              title: 'Lọc phòng theo tầng, loại phòng và tầm giá',
              description:
                  'Dùng thanh tìm kiếm và các bộ lọc phía trên để chọn phòng thuê nguyên căn hoặc giường ở ghép còn chỗ.',
              cue: 'Giá thuê và trạng thái trống cập nhật theo thời gian thực',
            ),
            SmartStayGuideStep(
              title: 'Xem chi tiết ảnh thực tế và Video Tour',
              description:
                  'Chạm vào phòng bạn quan tâm để kiểm tra diện tích, tiện nghi đi kèm và xem video quay thực tế không gian.',
              cue: 'Đọc kỹ quy định đặt cọc và chi phí điện nước đi kèm',
            ),
            SmartStayGuideStep(
              title: 'Gửi phiếu đăng ký thuê phòng trực tuyến',
              description:
                  'Nhấn Đăng ký thuê phòng, điền ngày dự kiến dọn vào và ghi chú. Ban Quản lý sẽ liên hệ xác nhận trong thời gian sớm nhất.',
              cue: 'Theo dõi trạng thái phiếu ngay trong mục Tổng quan / Hồ sơ',
            ),
          ],
          tip:
              'Sau khi Ban Quản lý duyệt phiếu và gán phòng, toàn bộ tính năng Hóa đơn, Ghi chỉ số, Báo sự cố và Nhắn tin sẽ tự động mở khóa.',
        );

      case 0:
        return const SmartStayPageGuideData(
          id: 'roomless_home',
          title: 'Tổng quan tài khoản mới',
          roleLabel: role,
          goal:
              'Theo dõi tiến độ đăng ký phòng và nắm các bước hoàn tất thủ tục nhận phòng trên SmartStay.',
          steps: [
            SmartStayGuideStep(
              title: 'Chọn phòng phù hợp tại mục Khám phá phòng',
              description:
                  'Nếu bạn chưa gửi yêu cầu thuê, nhấn vào mục Khám phá phòng để xem danh sách phòng trống và gửi phiếu đăng ký.',
              cue: 'Một tài khoản chỉ cần gửi 1 phiếu cho phòng ưng ý',
            ),
            SmartStayGuideStep(
              title: 'Theo dõi trạng thái duyệt phiếu đăng ký',
              description:
                  'Kiểm tra thông báo phản hồi từ Ban Quản lý về lịch xem phòng, ký hợp đồng và bàn giao phòng.',
              cue: 'Các mục Hóa đơn, Sự cố sẽ tự mở sau khi nhận phòng',
            ),
            SmartStayGuideStep(
              title: 'Hỏi Trợ lý SmartStay nếu cần tư vấn nhanh',
              description:
                  'Mở Trợ lý AI để hỏi về phòng còn trống, mức giá, nội quy lưu trú hoặc thủ tục ký hợp đồng.',
              cue: 'Hoạt động 24/7 trên cả điện thoại và trình duyệt',
            ),
          ],
          tip:
              'Hãy cập nhật đầy đủ số điện thoại và email trong mục Hồ sơ để Ban Quản lý liên hệ duyệt phòng nhanh chóng.',
        );

      case 3:
        return const SmartStayPageGuideData(
          id: 'roomless_ai',
          title: 'Trợ lý tư vấn SmartStay',
          roleLabel: role,
          goal:
              'Hỏi nhanh danh sách phòng trống, tầm giá, tiện ích tòa nhà và quy trình đăng ký lưu trú.',
          steps: [
            SmartStayGuideStep(
              title: 'Bắt đầu bằng các câu hỏi gợi ý',
              description:
                  'Chạm vào các gợi ý ngay trên màn hình để xem nhanh phòng còn trống hoặc giường ở ghép đang mở cho thuê.',
              cue: 'Tự động tra cứu phòng mở thuê mới nhất',
            ),
            SmartStayGuideStep(
              title: 'Nêu rõ ngân sách và nhu cầu của bạn',
              description:
                  'Ví dụ: "Tìm giúp tôi phòng dưới 4 triệu còn trống" để trợ lý lọc nhanh các lựa chọn phù hợp nhất.',
              cue: 'Không thu thập hay lộ thông tin cá nhân sang tài khoản khác',
            ),
          ],
          tip:
              'Sau khi trợ lý gợi ý mã phòng phù hợp, bạn có thể sang mục Khám phá phòng để xem ảnh, Video Tour và bấm đăng ký.',
        );

      case 5:
        return const SmartStayPageGuideData(
          id: 'roomless_community',
          title: 'Thông báo & Nội quy',
          roleLabel: role,
          goal:
              'Xem trước nội quy khu lưu trú, chính sách giờ giấc và các thông báo chung của tòa nhà.',
          steps: [
            SmartStayGuideStep(
              title: 'Đọc kỹ nội quy khu lưu trú trước khi dọn vào',
              description:
                  'Nắm rõ quy định về giờ giấc ra vào, gửi xe, tiếp khách và phân loại rác tại khu nhà.',
              cue: 'Giúp quá trình nhận phòng và sinh hoạt thuận lợi',
            ),
            SmartStayGuideStep(
              title: 'Theo dõi phản hồi cá nhân từ Ban Quản lý',
              description:
                  'Mọi cập nhật duyệt phiếu đăng ký phòng dành riêng cho tài khoản của bạn sẽ hiển thị tại đây.',
              cue: 'Dữ liệu thông báo cá nhân được bảo mật theo tài khoản',
            ),
          ],
          tip:
              'Nếu có thắc mắc về điều khoản nội quy, bạn có thể hỏi trực tiếp Trợ lý SmartStay để được giải thích nhanh.',
        );

      case 6:
      default:
        return const SmartStayPageGuideData(
          id: 'roomless_profile',
          title: 'Hồ sơ cá nhân',
          roleLabel: role,
          goal:
              'Kiểm tra và cập nhật thông tin liên hệ để Ban Quản lý thuận tiện duyệt phiếu và lập hợp đồng thuê.',
          steps: [
            SmartStayGuideStep(
              title: 'Kiểm tra họ tên, số điện thoại và email',
              description:
                  'Đảm bảo thông tin liên hệ chính xác để nhận thông báo duyệt phòng và lập hợp đồng điện tử.',
              cue: 'Thông tin này chỉ hiển thị cho bạn và Ban Quản lý',
            ),
            SmartStayGuideStep(
              title: 'Đổi mật khẩu hoặc tùy chỉnh giao diện Sáng/Tối',
              description:
                  'Sử dụng các tùy chọn bảo mật tài khoản và chế độ hiển thị phù hợp khi sử dụng vào ban đêm.',
              cue: 'Trạng thái giao diện tự động lưu cho lần đăng nhập sau',
            ),
          ],
          tip:
              'Khi hợp đồng thuê được kích hoạt, thông tin mã hợp đồng, ngày hiệu lực và danh mục tài sản bàn giao sẽ xuất hiện ngay tại trang này.',
        );
    }
  }

  static SmartStayPageGuideData _resolveResidentGuide(
    int screenIndex, {
    required int residentServiceTab,
    String? roomCode,
  }) {
    final roomSuffix =
        (roomCode != null && roomCode.trim().isNotEmpty) ? ' · ${roomCode.trim()}' : '';
    final role = 'Cư dân$roomSuffix';

    switch (screenIndex) {
      case 0:
        return SmartStayPageGuideData(
          id: 'resident_home',
          title: 'Tổng quan cư dân',
          roleLabel: role,
          goal:
              'Xem nhanh tình trạng hóa đơn kỳ này, hợp đồng hiện tại, chỉ số điện nước và các sự cố của phòng bạn.',
          steps: const [
            SmartStayGuideStep(
              title: 'Kiểm tra 4 thẻ trạng thái của phòng',
              description:
                  'Nắm nhanh số tiền hóa đơn cần thanh toán, hạn hợp đồng, chỉ số công tơ gần nhất và số sự cố đang mở.',
              cue: 'Dữ liệu chỉ thuộc phạm vi phòng của bạn',
            ),
            SmartStayGuideStep(
              title: 'Chạm trực tiếp vào thẻ để đi tới tác vụ',
              description:
                  'Bấm vào thẻ Hóa đơn, Sự cố hoặc Tiện ích để mở ngay màn hình tương ứng mà không cần tìm trong menu.',
              cue: 'Hỗ trợ lối tắt nhanh cho thao tác thường dùng',
            ),
            SmartStayGuideStep(
              title: 'Dùng AI Copilot khi cần giải đáp số liệu',
              description:
                  'Mở ngăn AI Copilot ở góc phải trên để hỏi nhanh tiền điện tháng này tăng do đâu hoặc tiến độ sửa chữa của phòng.',
              cue: 'Bấm Làm mới trên thanh trên cùng để đồng bộ tức thì',
            ),
          ],
          tip:
              'Thanh danh mục bên trái cho phép truy cập thẳng từng tiện ích như Hóa đơn, Chia tiền, Ghi chỉ số, Vé khách IoT và Chợ đồ cũ.',
        );

      case 1:
        return SmartStayPageGuideData(
          id: 'resident_invoices',
          title: 'Hóa đơn & VietQR',
          roleLabel: role,
          goal:
              'Kiểm tra minh bạch từng khoản tiền phòng, bậc thang điện nước và thanh toán nhanh bằng VietQR không sai sót.',
          steps: const [
            SmartStayGuideStep(
              title: 'Chọn kỳ hóa đơn cần kiểm tra',
              description:
                  'Mở hóa đơn tháng hiện tại hoặc hóa đơn các kỳ trước để đối chiếu tiền phòng, phí dịch vụ và chỉ số điện nước.',
              cue: 'Hiển thị rõ từng dòng chi tiết và tổng tiền phải trả',
            ),
            SmartStayGuideStep(
              title: 'Chọn kênh thanh toán phù hợp',
              description:
                  'Chuyển đổi giữa VietQR, ví điện tử hoặc Tiền mặt để xem đúng hướng dẫn thanh toán tương ứng.',
              cue: 'Khuyên dùng VietQR để tự điền đúng số tiền và nội dung',
            ),
            SmartStayGuideStep(
              title: 'Quét mã QR và theo dõi trạng thái đối soát',
              description:
                  'Mở ứng dụng ngân hàng quét trực tiếp mã QR hiển thị trên màn hình. Sau khi thanh toán, trạng thái sẽ cập nhật sang Đã thanh toán.',
              cue: 'Giữ lại ảnh biên lai nếu cần đối chiếu nhanh với Quản lý',
            ),
          ],
          tip:
              'Nếu phòng bạn ở ghép nhiều người, chuyển sang mục Chia tiền phòng để lấy đúng số tiền và mã QR riêng cho từng thành viên.',
        );

      case 2:
        return _resolveResidentServiceTabGuide(
          residentServiceTab,
          roleLabel: role,
        );

      case 3:
        return SmartStayPageGuideData(
          id: 'resident_ai',
          title: 'Trợ lý SmartStay',
          roleLabel: role,
          goal:
              'Giải đáp tức thì về hóa đơn phòng bạn, tiến độ sửa sự cố, nội quy tòa nhà và hướng dẫn sử dụng tiện ích.',
          steps: const [
            SmartStayGuideStep(
              title: 'Chạm câu hỏi gợi ý hoặc gõ câu hỏi tự nhiên',
              description:
                  'Bạn có thể hỏi về tổng tiền hóa đơn tháng này, cách chia tiền phòng, hoặc kiểm tra phiếu sự cố đang xử lý.',
              cue: 'Trợ lý chỉ tra cứu dữ liệu thuộc đúng phòng của bạn',
            ),
            SmartStayGuideStep(
              title: 'Gõ ký tự @ để gắn ngữ cảnh nhanh',
              description:
                  'Dùng thẻ gợi ý như @HoaDon hoặc @SuCo để câu trả lời ngắn gọn, bám sát đúng khoản mục cần xem.',
              cue: 'Hỗ trợ chọn chế độ Tự động, Phân tích sâu hoặc Tóm tắt nhanh',
            ),
            SmartStayGuideStep(
              title: 'Theo dõi trạng thái kết nối AI ở đầu trang',
              description:
                  'Nhãn Gemini Online cho biết mô hình AI đang hoạt động trực tuyến; khi hết hạn mức, hệ thống tự chuyển sang chế độ tra cứu dự phòng an toàn.',
              cue: 'Bảo mật tuyệt đối: không thể xem dữ liệu phòng khác',
            ),
          ],
          tip:
              'Ở mọi màn hình khác (trừ màn Nhắn tin), bạn đều có thể bấm nút AI Copilot trên thanh trên cùng để hỏi ngay theo trang đang xem.',
        );

      case 4:
        return SmartStayPageGuideData(
          id: 'resident_tickets',
          title: 'Báo sự cố',
          roleLabel: role,
          goal:
              'Gửi yêu cầu sửa chữa thiết bị kèm ảnh chụp và theo dõi tiến độ xử lý trực tiếp từ kỹ thuật viên.',
          steps: const [
            SmartStayGuideStep(
              title: 'Nhấn Báo sự cố mới và chọn đúng danh mục',
              description:
                  'Chọn đúng loại sự cố (Điện, Đường ống nước, Máy lạnh, Internet...) cùng mức độ ưu tiên để điều phối đúng kỹ thuật viên.',
              cue: 'Mô tả rõ vị trí hỏng và thời gian bạn có mặt ở phòng',
            ),
            SmartStayGuideStep(
              title: 'Đính kèm ảnh hiện trường (khuyến nghị)',
              description:
                  'Chụp ảnh rõ vị trí rò rỉ hoặc lỗi thiết bị giúp kỹ thuật viên mang sẵn đúng linh kiện ngay trong lần đến đầu tiên.',
              cue: 'Phiếu sẽ xuất hiện ngay trên bảng Kanban của Ban Quản lý',
            ),
            SmartStayGuideStep(
              title: 'Theo dõi trạng thái và bình luận 2 chiều',
              description:
                  'Mở phiếu đã gửi để xem tên kỹ thuật viên tiếp nhận, tiến độ Chờ xử lý -> Đang sửa -> Hoàn thành và trao đổi trực tiếp.',
              cue: 'Bạn chỉ thấy các phiếu thuộc phòng mình, bảo mật riêng tư',
            ),
          ],
          tip:
              'Với sự cố nguy hiểm như chập điện hoặc vỡ ống nước lớn, hãy chọn mức Khẩn cấp và gọi ngay hotline Ban Quản lý.',
        );

      case 5:
        return SmartStayPageGuideData(
          id: 'resident_community',
          title: 'Thông báo & Nội quy',
          roleLabel: role,
          goal:
              'Cập nhật thông báo mới nhất của tòa nhà, lịch bảo trì, sự kiện cộng đồng và nội quy lưu trú.',
          steps: const [
            SmartStayGuideStep(
              title: 'Đọc các thông báo vận hành mới nhất',
              description:
                  'Theo dõi lịch cắt điện nước, lịch vệ sinh, thay đổi phí dịch vụ và thông báo riêng gửi tới tài khoản của bạn.',
              cue: 'Thông báo cá nhân của người khác luôn được ẩn tuyệt đối',
            ),
            SmartStayGuideStep(
              title: 'Xem và đăng ký tham gia sự kiện tòa nhà',
              description:
                  'Kiểm tra các hoạt động giao lưu cư dân và bấm tham gia ngay trong thẻ sự kiện nếu phù hợp lịch trình.',
              cue: 'Giúp kết nối cộng đồng cư dân văn minh',
            ),
            SmartStayGuideStep(
              title: 'Tra cứu nội quy bất cứ lúc nào',
              description:
                  'Xem lại quy định giờ giấc, tiếp khách, an toàn PCCC và giữ gìn vệ sinh chung khi cần đối chiếu.',
              cue: 'Dùng thanh tìm kiếm để lọc nhanh theo từ khóa',
            ),
          ],
          tip:
              'Nên kiểm tra Bảng tin ít nhất 1–2 lần/tuần để nắm kịp các thông báo bảo trì thang máy hoặc lịch chốt điện nước.',
        );

      case 6:
        return SmartStayPageGuideData(
          id: 'resident_profile',
          title: 'Hồ sơ & Hợp đồng',
          roleLabel: role,
          goal:
              'Xem chi tiết hợp đồng thuê phòng, thời hạn hiệu lực, tiền đặt cọc và danh mục tài sản bàn giao.',
          steps: const [
            SmartStayGuideStep(
              title: 'Kiểm tra thông tin cá nhân và phòng đang ở',
              description:
                  'Đối chiếu họ tên, mã số sinh viên/CCCD, số điện thoại và mã phòng đang lưu trú của bạn.',
              cue: 'Liên hệ Ban Quản lý nếu cần cập nhật giấy tờ định danh',
            ),
            SmartStayGuideStep(
              title: 'Xem chi tiết hợp đồng và tài sản bàn giao',
              description:
                  'Kiểm tra mã hợp đồng, ngày hết hạn, số tiền đặt cọc và hiện trạng bàn giao thiết bị trong phòng.',
              cue: 'Rất hữu ích khi đối chiếu lúc gia hạn hoặc trả phòng',
            ),
            SmartStayGuideStep(
              title: 'Quản lý bảo mật tài khoản và giao diện',
              description:
                  'Chủ động đổi mật khẩu định kỳ hoặc chuyển chế độ Sáng/Tối để đọc dịu mắt hơn trên điện thoại.',
              cue: 'Đăng xuất khi sử dụng trên máy tính công cộng',
            ),
          ],
          tip:
              'Trước khi hết hạn hợp đồng 30 ngày, hãy thông báo sớm cho Ban Quản lý để làm thủ tục gia hạn hoặc đặt lịch trả phòng.',
        );

      case 7:
        return SmartStayPageGuideData(
          id: 'resident_discovery',
          title: 'Khám phá phòng',
          roleLabel: role,
          goal:
              'Tham khảo các phòng trống hoặc giường ở ghép khác trong hệ thống khi có nhu cầu chuyển phòng hoặc giới thiệu bạn bè.',
          steps: const [
            SmartStayGuideStep(
              title: 'Lọc theo tầng, mức giá và loại phòng',
              description:
                  'Dùng các bộ lọc nhanh để so sánh diện tích, giá thuê và tiện nghi giữa các phòng đang còn trống.',
              cue: 'Hiển thị tình trạng phòng trống cập nhật liên tục',
            ),
            SmartStayGuideStep(
              title: 'Xem ảnh thực tế và Video Tour không gian',
              description:
                  'Chạm vào thẻ phòng để xem chi tiết góc quay video và danh sách nội thất có sẵn.',
              cue: 'Thuận tiện chia sẻ thông tin khi rủ bạn ở ghép',
            ),
            SmartStayGuideStep(
              title: 'Gửi yêu cầu đổi phòng nếu có nhu cầu',
              description:
                  'Khi muốn chuyển sang phòng phù hợp hơn, gửi yêu cầu trực tiếp để Ban Quản lý xem xét và sắp xếp thời điểm bàn giao.',
              cue: 'Yêu cầu sẽ được Ban Quản lý phản hồi ngay trong hệ thống',
            ),
          ],
          tip:
              'Nếu bạn muốn mời bạn bè vào ở ghép phòng hiện tại, hãy kiểm tra sức chứa phòng và trao đổi trước với Ban Quản lý.',
        );

      case 8:
      default:
        return SmartStayPageGuideData(
          id: 'resident_social',
          title: 'Bạn bè & Nhắn tin',
          roleLabel: role,
          goal:
              'Kết bạn, trò chuyện nhóm phòng, gửi ảnh và thực hiện cuộc gọi thoại/video ngay trong ứng dụng SmartStay.',
          steps: const [
            SmartStayGuideStep(
              title: 'Chuyển đổi giữa Tin nhắn, Bạn bè, Lời mời và Cuộc gọi',
              description:
                  'Sử dụng 4 tab bên cột trái để xem hội thoại hiện có, tìm kiếm bạn mới, duyệt lời mời kết bạn hoặc xem lịch sử cuộc gọi của riêng bạn.',
              cue: 'Lịch sử cuộc gọi được bảo mật riêng theo người tham gia',
            ),
            SmartStayGuideStep(
              title: 'Gửi ảnh/video, tag @tên và quản lý nhóm như Zalo',
              description:
                  'Gõ @ hoặc bấm nút @ trong nhóm để tag @Mọi người hay từng thành viên. Bấm biểu tượng (i) hoặc tên nhóm phía trên để đổi tên, đổi ảnh nhóm, thêm/xóa thành viên, chuyển quyền trưởng nhóm hoặc tìm tin nhắn.',
              cue: 'Hỗ trợ ảnh ≤ 10MB, video MP4/WebM/MOV ≤ 20MB',
            ),
            SmartStayGuideStep(
              title: 'Thả cảm xúc Emoji hoặc thu hồi tin nhắn đã gửi',
              description:
                  'Di chuột vào bong bóng tin nhắn (trên máy tính) hoặc nhấn giữ (trên điện thoại) để thả cảm xúc nhanh hoặc bấm dấu ba chấm để thu hồi.',
              cue: 'Nút AI nổi tự động ẩn tại màn này để không che nút Gửi',
            ),
          ],
          tip:
              'Để giữ môi trường trao đổi văn minh, tài khoản vi phạm spam có thể bị tạm khóa quyền nhắn tin theo chính sách Ban Quản lý.',
        );
    }
  }

  static SmartStayPageGuideData _resolveResidentServiceTabGuide(
    int tabIndex, {
    required String roleLabel,
  }) {
    switch (tabIndex) {
      case 0:
        return SmartStayPageGuideData(
          id: 'resident_split_bill',
          title: 'Chia tiền phòng ở ghép',
          roleLabel: roleLabel,
          goal:
              'Chia công bằng tổng hóa đơn kỳ mới nhất cho từng thành viên cùng phòng và tạo mã QR chuyển khoản riêng từng người.',
          steps: const [
            SmartStayGuideStep(
              title: 'Kiểm tra tổng hóa đơn kỳ hiện tại và danh sách thành viên',
              description:
                  'Hệ thống tự động lấy kỳ hóa đơn mới nhất của phòng và liệt kê đủ tất cả thành viên đang lưu trú cùng phòng.',
              cue: 'Khớp chính xác 100% với tổng tiền bên mục Hóa đơn',
            ),
            SmartStayGuideStep(
              title: 'Xem tỷ lệ chia và phần tiền từng thành viên',
              description:
                  'Kiểm tra số tiền phải đóng của từng người cùng trạng thái Đã nộp / Chưa nộp minh bạch.',
              cue: 'Tránh nhầm lẫn khi chia tiền điện nước cuối tháng',
            ),
            SmartStayGuideStep(
              title: 'Mở mã VietQR riêng để chuyển khoản đúng phần mình',
              description:
                  'Mỗi thành viên có thể chọn phương thức thanh toán và quét mã QR đã điền sẵn số tiền phần chia của mình.',
              cue: 'Tiến độ thu tổng của phòng cập nhật ngay sau khi xác nhận',
            ),
          ],
          tip:
              'Bạn có thể chuyển nhanh giữa 4 tiện ích (Chia tiền, Quét công tơ, Vé khách, Chợ đồ cũ) ngay trên thanh tab hoặc thanh danh mục bên trái.',
        );

      case 1:
        return SmartStayPageGuideData(
          id: 'resident_meter_scan',
          title: 'AI Quét công tơ điện nước',
          roleLabel: roleLabel,
          goal:
              'Tự ghi nhận và đối chiếu chỉ số điện nước định kỳ, ước tính chi phí trước khi Ban Quản lý chốt hóa đơn.',
          steps: const [
            SmartStayGuideStep(
              title: 'Chọn loại đồng hồ cần ghi (Điện, Nước hoặc Cả hai)',
              description:
                  'Kiểm tra chỉ số kỳ trước đã được khóa tự động từ hóa đơn chốt gần nhất để đảm bảo mốc đối chiếu chính xác.',
              cue: 'Ô kỳ trước được khóa chỉ đọc để tránh gõ nhầm',
            ),
            SmartStayGuideStep(
              title: 'Chụp ảnh công tơ để AI đọc số hoặc nhập thủ công',
              description:
                  'Tải ảnh chụp rõ mặt đồng hồ để AI gợi ý chỉ số mới, hoặc nhập trực tiếp số hiện tại đang hiển thị trên đồng hồ.',
              cue: 'Hệ thống tự cảnh báo đỏ nếu chỉ số mới nhỏ hơn kỳ trước',
            ),
            SmartStayGuideStep(
              title: 'Xem mức tiêu thụ và lưu vào Sổ theo dõi cá nhân',
              description:
                  'Đối chiếu sản lượng tiêu thụ tạm tính và số tiền ước lượng theo bậc thang, sau đó bấm Lưu để theo dõi biến động hàng tuần.',
              cue: 'Giúp phát hiện sớm thiết bị rò điện hoặc rò nước bất thường',
            ),
          ],
          tip:
              'Nên chụp ảnh mặt công tơ thẳng góc, đủ sáng vào cùng một ngày mỗi tuần để dễ kiểm soát chi phí điện nước trong tháng.',
        );

      case 2:
        return SmartStayPageGuideData(
          id: 'resident_guest_pass',
          title: 'Vé khách vãng lai (IoT)',
          roleLabel: roleLabel,
          goal:
              'Đăng ký trước thông tin người thân/bạn bè đến thăm và tạo mã QR ra vào có thời hạn hợp lệ.',
          steps: const [
            SmartStayGuideStep(
              title: 'Điền họ tên khách và khung giờ dự kiến ghé thăm',
              description:
                  'Nhập chính xác thông tin khách đến thăm và chọn thời gian hiệu lực phù hợp với nội quy tiếp khách của tòa nhà.',
              cue: 'Mỗi vé chỉ có hiệu lực trong khung giờ bạn đăng ký',
            ),
            SmartStayGuideStep(
              title: 'Tạo vé và chia sẻ mã QR cho khách',
              description:
                  'Sau khi tạo thành công, gửi mã vé để khách xuất trình tại cổng bảo vệ hoặc quét qua điểm kiểm soát IoT.',
              cue: 'Vé tự động hết hiệu lực sau khi kết thúc thời gian đăng ký',
            ),
            SmartStayGuideStep(
              title: 'Chủ động hủy vé nếu khách thay đổi lịch',
              description:
                  'Nếu khách hủy hẹn, nhấn nút Hủy vé trong danh sách để thu hồi quyền ra vào ngay lập tức.',
              cue: 'Đảm bảo an ninh cho cả phòng và tòa nhà',
            ),
          ],
          tip:
              'Không chia sẻ mã vé khách lên mạng xã hội công khai; mỗi lượt khách đến nên tạo một vé riêng để dễ quản lý.',
        );

      case 3:
      default:
        return SmartStayPageGuideData(
          id: 'resident_marketplace',
          title: 'Chợ đồ cũ sinh viên',
          roleLabel: roleLabel,
          goal:
              'Mua bán, trao đổi đồ dùng học tập và vật dụng sinh hoạt nội bộ an toàn ngay trong cộng đồng SmartStay.',
          steps: const [
            SmartStayGuideStep(
              title: 'Lọc theo danh mục đồ dùng cần tìm',
              description:
                  'Dùng các chip danh mục (Sách vở, Điện tử, Đồ gia dụng...) để tìm nhanh món đồ bạn cần với mức giá sinh viên.',
              cue: 'Ưu tiên giao dịch trực tiếp ngay trong tòa nhà',
            ),
            SmartStayGuideStep(
              title: 'Xem ảnh/video thực tế và liên hệ người đăng',
              description:
                  'Mở chi tiết tin đăng để kiểm tra tình trạng món đồ, giá bán và nhắn tin hẹn xem đồ trực tiếp với cư dân đăng bán.',
              cue: 'Kiểm tra kỹ món đồ trước khi thanh toán',
            ),
            SmartStayGuideStep(
              title: 'Đăng tin thanh lý hoặc gỡ bài khi đã bán xong',
              description:
                  'Nhấn Đăng tin mới, nhập tên món đồ, giá mong muốn và mô tả trung thực; nhớ xóa hoặc đóng tin sau khi đã bán.',
              cue: 'Giúp bảng tin luôn gọn gàng và cập nhật món còn hàng',
            ),
          ],
          tip:
              'Chỉ giao dịch các vật dụng hợp pháp và tuân thủ nội quy khu lưu trú; nên gặp trao đổi tại sảnh chung có camera.',
        );
    }
  }
}

/// Hiển thị bảng hướng dẫn sử dụng từng bước theo đúng trang/tab hiện tại.
/// - Desktop (`>= 600px`): Dialog gọn gàng, phẳng, viền tinh tế.
/// - Mobile (`< 600px`): Bottom sheet cuộn mượt, tôn trọng vùng an toàn.
Future<void> showSmartStayPageGuide(
  BuildContext context, {
  required SmartStayPageGuideData guide,
}) {
  final width = MediaQuery.of(context).size.width;
  if (width < 600) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SmartStayPageGuideView(
        guide: guide,
        isBottomSheet: true,
      ),
    );
  }
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 468, maxHeight: 680),
        child: _SmartStayPageGuideView(
          guide: guide,
          isBottomSheet: false,
        ),
      ),
    ),
  );
}

class _SmartStayPageGuideView extends StatefulWidget {
  final SmartStayPageGuideData guide;
  final bool isBottomSheet;

  const _SmartStayPageGuideView({
    required this.guide,
    required this.isBottomSheet,
  });

  @override
  State<_SmartStayPageGuideView> createState() =>
      _SmartStayPageGuideViewState();
}

class _SmartStayPageGuideViewState extends State<_SmartStayPageGuideView> {
  int _activeStep = 0;

  @override
  Widget build(BuildContext context) {
    final surface = SmartStayColors.surfaceOf(context);
    final surfaceSubtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final secondaryInk = SmartStayColors.secondaryInkOf(context);
    final mutedInk = SmartStayColors.mutedInkOf(context);
    final accent = SmartStayColors.accentOf(context);
    final accentFill = SmartStayColors.accentFillOf(context);
    final accentSoft = SmartStayColors.accentSoftOf(context);
    final success = SmartStayColors.successOf(context);
    final successSoft = SmartStayColors.successSoftOf(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    final steps = widget.guide.steps;
    final total = steps.isEmpty ? 1 : steps.length;
    final safeStep = _activeStep.clamp(0, total - 1);
    final progress = (safeStep + 1) / total;
    final isLast = safeStep >= total - 1;

    final borderRadius = widget.isBottomSheet
        ? const BorderRadius.vertical(top: Radius.circular(18))
        : BorderRadius.circular(14);

    final maxHeight = widget.isBottomSheet
        ? MediaQuery.of(context).size.height * 0.86
        : 660.0;

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: 'Hướng dẫn sử dụng: ${widget.guide.title}',
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          color: surface,
          shape: RoundedRectangleBorder(
            borderRadius: borderRadius,
            side: BorderSide(color: border, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.isBottomSheet)
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 2),
                    decoration: BoxDecoration(
                      color: SmartStayColors.borderStrongOf(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),

              // ===== HEADER =====
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 36,
                        height: 36,
                        margin: const EdgeInsets.only(top: 2),
                        decoration: BoxDecoration(
                          color: accentSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.25),
                            width: 1,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            '!',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: accent,
                              height: 1.0,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'HƯỚNG DẪN SỬ DỤNG',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: accent,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: surfaceSubtle,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: border, width: 1),
                                ),
                                child: Text(
                                  widget.guide.roleLabel,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: secondaryInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Semantics(
                            header: true,
                            child: Text(
                              widget.guide.title,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: ink,
                                height: 1.25,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.guide.goal,
                            style: TextStyle(
                              fontSize: 13,
                              color: secondaryInk,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('page_guide_close_btn'),
                      tooltip: 'Đóng hướng dẫn',
                      onPressed: () => Navigator.of(context).pop(),
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: Icon(Icons.close_rounded, color: mutedInk, size: 20),
                    ),
                  ],
                ),
              ),

              // ===== PROGRESS BAR =====
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Bước ${safeStep + 1} / $total',
                          key: const Key('page_guide_step_counter'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            fontFeatures: SmartStayTypography.tabularFeatures,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Chạm từng bước để xem chi tiết',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: mutedInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        height: 4,
                        color: border,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AnimatedFractionallySizedBox(
                            duration: reducedMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            widthFactor: progress,
                            child: Container(color: accentFill),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Divider(height: 1, thickness: 1, color: border),

              // ===== STEP LIST + TIP (SCROLLABLE) =====
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < steps.length; i++) ...[
                        _buildStepCard(
                          context: context,
                          index: i,
                          step: steps[i],
                          isActive: i == safeStep,
                          isDone: i < safeStep,
                          surface: surface,
                          surfaceSubtle: surfaceSubtle,
                          border: border,
                          ink: ink,
                          secondaryInk: secondaryInk,
                          mutedInk: mutedInk,
                          accent: accent,
                          accentFill: accentFill,
                          accentSoft: accentSoft,
                          success: success,
                          successSoft: successSoft,
                          reducedMotion: reducedMotion,
                        ),
                        if (i < steps.length - 1) const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 14),
                      // Operational Tip callout
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: border, width: 1),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.info_outline_rounded,
                                size: 17,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Lưu ý nhanh',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    widget.guide.tip,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: secondaryInk,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              Divider(height: 1, thickness: 1, color: border),

              // ===== FOOTER NAVIGATION =====
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  widget.isBottomSheet
                      ? (MediaQuery.of(context).padding.bottom > 0 ? 12 : 16)
                      : 14,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: OutlinedButton(
                        key: const Key('page_guide_prev_btn'),
                        onPressed: safeStep > 0
                            ? () => setState(() => _activeStep = safeStep - 1)
                            : null,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          foregroundColor: ink,
                          side: BorderSide(color: border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: const Text(
                          'Bước trước',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FilledButton(
                        key: const Key('page_guide_next_btn'),
                        onPressed: () {
                          if (isLast) {
                            Navigator.of(context).pop();
                          } else {
                            setState(() => _activeStep = safeStep + 1);
                          }
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(96, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          backgroundColor: accentFill,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          isLast ? 'Đã hiểu' : 'Bước tiếp theo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepCard({
    required BuildContext context,
    required int index,
    required SmartStayGuideStep step,
    required bool isActive,
    required bool isDone,
    required Color surface,
    required Color surfaceSubtle,
    required Color border,
    required Color ink,
    required Color secondaryInk,
    required Color mutedInk,
    required Color accent,
    required Color accentFill,
    required Color accentSoft,
    required Color success,
    required Color successSoft,
    required bool reducedMotion,
  }) {
    final stepNumber = (index + 1).toString().padLeft(2, '0');
    final cardBg = isActive ? accentSoft : surfaceSubtle;
    final cardBorder = isActive ? accent.withValues(alpha: 0.45) : border;

    return MergeSemantics(
      child: Semantics(
        selected: isActive,
        child: Material(
          color: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: cardBorder, width: isActive ? 1.25 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('page_guide_step_$index'),
            onTap: () => setState(() => _activeStep = index),
            child: AnimatedContainer(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 28,
                      height: 28,
                      margin: const EdgeInsets.only(top: 1),
                      decoration: BoxDecoration(
                        color: isDone
                            ? successSoft
                            : (isActive ? accentFill : surface),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDone
                              ? success.withValues(alpha: 0.4)
                              : (isActive ? accentFill : border),
                          width: 1,
                        ),
                      ),
                      child: Center(
                        child: isDone
                            ? Icon(Icons.check_rounded, size: 16, color: success)
                            : Text(
                                stepNumber,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isActive ? Colors.white : mutedInk,
                                  fontFeatures:
                                      SmartStayTypography.tabularFeatures,
                                ),
                              ),
                      ),
                    ),
                  ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        step.description,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: secondaryInk,
                          height: 1.45,
                        ),
                      ),
                      if (isActive &&
                          step.cue != null &&
                          step.cue!.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.3),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.arrow_right_alt_rounded,
                                size: 15,
                                color: accent,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  step.cue!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

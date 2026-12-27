/* ============================================================================
   SmartStay Contextual Step-by-Step Page Guide (Web Admin & Web Portal)
   Tự nhận biết route, tab đang mở và vai trò (Admin / Quản lý / Kỹ thuật / Cư dân)
   để hiển thị hướng dẫn từng bước chuyên nghiệp, không nhựa AI.
   ============================================================================ */
(function () {
    'use strict';

    function getCurrentRole() {
        return (document.body.getAttribute('data-ss-role') || 'CuDan').trim();
    }

    function roleDisplay(role) {
        if (role === 'Admin') return 'Quản trị viên (Admin)';
        if (role === 'QuanLy') return 'Ban Quản lý';
        if (role === 'KyThuat') return 'Kỹ thuật viên';
        return 'Cư dân';
    }

    function resolveGuide(pathname, search, hash, role) {
        var p = (pathname || '/').toLowerCase();
        var params = new URLSearchParams(search || '');
        var tab = (params.get('tab') || (hash || '').replace(/^#/, '') || '').toLowerCase();

        // 1. Tổng quan vận hành
        if (p === '/' || p === '/home' || p === '/home/index') {
            return {
                title: 'Tổng quan vận hành',
                goal: 'Theo dõi nhanh tỷ lệ lấp đầy, doanh thu thực thu, công nợ chưa thu và sự cố khẩn cấp theo thời gian thực.',
                steps: [
                    {
                        title: 'Kiểm tra 4 chỉ số vận hành cốt lõi',
                        desc: 'Quan sát 4 thẻ KPI trên cùng để nắm tỷ lệ lấp đầy, tổng doanh thu kỳ hiện tại, số hóa đơn công nợ và số phiếu sự cố đang mở.',
                        cue: 'Dữ liệu đồng bộ từ Supabase PostgreSQL'
                    },
                    {
                        title: 'Lọc số liệu theo tòa nhà và chỉ số',
                        desc: 'Dùng bộ chọn Tòa nhà ở biểu đồ đường để tách riêng Khu A/B/C và chuyển qua lại giữa 3 tab Doanh thu, Tỷ lệ lấp đầy và Sự cố xử lý.',
                        cue: 'Chuyển tab ngay dưới biểu đồ đường'
                    },
                    {
                        title: 'Phân tích cơ cấu nguồn thu & đa chiều phòng',
                        desc: 'Nhấn trực tiếp vào từng lát hoặc chú thích của biểu đồ Donut để ẩn/hiện khoản thu và xem tổng tự tính lại. Kéo lọc dọc trên từng trục của biểu đồ song song để tìm phòng tiêu thụ điện nước bất thường.',
                        cue: 'Bấm lại lên trục để xóa bộ lọc'
                    },
                    {
                        title: 'Hỏi nhanh Trợ lý AI Copilot hoặc nhảy trang bằng Ctrl+K',
                        desc: 'Mở ngăn AI Copilot bên phải để phân tích sâu số liệu đang hiển thị trên màn hình, hoặc nhấn Ctrl+K để chuyển nhanh sang bất kỳ phân hệ nào.',
                        cue: 'Phím tắt: Ctrl+K (hoặc ⌘K trên Mac)'
                    }
                ],
                tip: 'Các số liệu công nợ và sự cố trên trang Tổng quan luôn khớp 100% với trang Hóa đơn và Kanban. Nhấn nút làm mới hoặc chuyển Light/Dark Mode trên thanh trên cùng bất cứ lúc nào.'
            };
        }

        // 2. Sơ đồ phòng (phân nhánh Admin/QuanLy vs KyThuat chỉ-xem)
        if (p.indexOf('/phong/sodo') === 0) {
            if (role === 'KyThuat') {
                return {
                    title: 'Thiết bị theo phòng (Chỉ xem)',
                    goal: 'Tra cứu nhanh trạng thái phòng, thiết bị và tình trạng khóa cửa IoT phục vụ công tác sửa chữa.',
                    steps: [
                        {
                            title: 'Lọc theo tòa nhà hoặc trạng thái phòng',
                            desc: 'Dùng các chip lọc phía trên để tìm nhanh phòng đang ở, phòng trống hoặc phòng đang bảo trì.',
                            cue: 'Chế độ Kỹ thuật viên: chỉ xem'
                        },
                        {
                            title: 'Mở thẻ phòng để kiểm tra thiết bị',
                            desc: 'Nhấn vào từng ô phòng để xem danh sách thiết bị, trạng thái vận hành và thông tin hỗ trợ xử lý sự cố.',
                            cue: 'Thông tin giá thuê và thao tác sửa giá được ẩn theo phân quyền'
                        },
                        {
                            title: 'Chuyển sang Kanban để cập nhật tiến độ sửa',
                            desc: 'Khi cần nhận việc hoặc chuyển trạng thái phiếu sửa chữa, mở mục Sự cố Kanban trên thanh bên hoặc nhấn Ctrl+K.',
                            cue: 'Điều hướng nhanh: /SuCo/Kanban'
                        }
                    ],
                    tip: 'Tài khoản Kỹ thuật viên chỉ có quyền xem trạng thái kỹ thuật để bảo mật thông tin tài chính và giá thuê phòng.'
                };
            }
            return {
                title: 'Sơ đồ phòng theo tầng',
                goal: 'Quản lý trực quan toàn bộ quỹ phòng, giường ở ghép Co-Living, cập nhật nhanh giá thuê và trạng thái vận hành.',
                steps: [
                    {
                        title: 'Lọc nhanh theo tòa nhà và trạng thái',
                        desc: 'Nhấn vào các chip Trống, Đang ở, Ở ghép còn chỗ hoặc Bảo trì để khoanh vùng đúng nhóm phòng cần xử lý.',
                        cue: 'Số lượng phòng trên từng chip tự động cập nhật'
                    },
                    {
                        title: 'Mở chi tiết phòng & chỉnh sửa nhanh',
                        desc: 'Nhấn vào bất kỳ thẻ phòng nào để xem danh sách giường, cư dân đang ở, ghi chỉ số điện nước hoặc sửa nhanh Giá thuê và Trạng thái ngay trong hộp thoại.',
                        cue: 'Lưu trực tiếp vào bảng Phong trên Supabase'
                    },
                    {
                        title: 'Thêm phòng mới hoặc xử lý Check-out',
                        desc: 'Dùng nút Thêm phòng ở góc trên để tạo phòng nguyên căn hoặc ở ghép mới; dùng chức năng trả phòng trong chi tiết phòng khi kết thúc hợp đồng.',
                        cue: 'Đồng bộ realtime sang ứng dụng Flutter'
                    }
                ],
                tip: 'Mọi thay đổi Trạng thái hoặc Giá thuê tại Sơ đồ phòng sẽ tự đồng bộ sang trang Đăng phòng & Khám phá phòng của cư dân.'
            };
        }

        // 3. Đăng phòng & Duyệt đăng ký phòng
        if (p.indexOf('/phong/quanlydangphong') === 0) {
            if (tab === 'bookings') {
                return {
                    title: 'Duyệt đăng ký thuê & ở ghép',
                    goal: 'Tiếp nhận, trao đổi trực tiếp và phê duyệt phiếu đăng ký thuê phòng gửi từ cổng Cư dân.',
                    steps: [
                        {
                            title: 'Rà soát danh sách phiếu chờ duyệt',
                            desc: 'Kiểm tra thông tin người đăng ký, loại yêu cầu (Thuê mới hoặc Ở ghép), mã phòng mong muốn và ghi chú.',
                            cue: 'Số phiếu chờ duyệt hiển thị ngay trên menu bên trái'
                        },
                        {
                            title: 'Gọi Video tư vấn trước khi duyệt (tùy chọn)',
                            desc: 'Nhấn nút Gọi Video trên dòng phiếu để kết nối trực tiếp đúng ngữ cảnh đặt phòng với ứng viên.',
                            cue: 'Cuộc gọi tách biệt hoàn toàn với tổng đài sự cố'
                        },
                        {
                            title: 'Phê duyệt hoặc Từ chối phiếu',
                            desc: 'Nhấn Duyệt để gán phòng và kích hoạt quyền cư dân, hoặc Từ chối kèm lý do rõ ràng để hệ thống thông báo lại cho ứng viên.',
                            cue: 'Tự động cập nhật trạng thái phòng & giường'
                        }
                    ],
                    tip: 'Khi từ chối phiếu, luôn nhập lý do cụ thể để ứng viên biết cần chọn phòng khác hay bổ sung thông tin gì.'
                };
            }
            return {
                title: 'Đăng phòng & Video Tour',
                goal: 'Quản lý hình ảnh, Video Tour HD, giá niêm yết và trạng thái mở cho thuê hiển thị trên màn Khám phá phòng.',
                steps: [
                    {
                        title: 'Chọn phòng cần biên tập nội dung',
                        desc: 'Lọc theo tòa nhà hoặc tìm mã phòng, sau đó nhấn Chỉnh sửa để mở trình biên tập thông tin niêm yết.',
                        cue: 'Hỗ trợ ảnh độ phân giải cao và Video Tour'
                    },
                    {
                        title: 'Cập nhật giá thuê, mô tả và media',
                        desc: 'Tải lên ảnh/video lên kho lưu trữ Supabase Storage, điều chỉnh giá thuê và tiện ích đi kèm rồi nhấn Lưu.',
                        cue: 'Giá thuê và trạng thái tự đồng bộ với Sơ đồ phòng'
                    },
                    {
                        title: 'Bật công tắc Mở cho thuê hoặc Ghim nổi bật',
                        desc: 'Gạt công tắc ngay trên thẻ phòng để ẩn/hiện tin đăng trên ứng dụng cư dân mà không cần xóa dữ liệu phòng.',
                        cue: 'Chuyển sang tab Duyệt đăng ký khi có phiếu mới'
                    }
                ],
                tip: 'Video Tour được lưu trữ trên Supabase Storage nên phát mượt trên cả Web Admin và Flutter Client.'
            };
        }

        // 4. Sự cố Kanban
        if (p.indexOf('/suco/kanban') === 0) {
            return {
                title: 'Điều phối sự cố Kanban',
                goal: 'Theo dõi vòng đời phiếu bảo trì từ Chờ xử lý → Đang sửa → Hoàn thành, đảm bảo đúng cam kết SLA.',
                steps: [
                    {
                        title: 'Ưu tiên phiếu khẩn cấp & sắp quá hạn SLA',
                        desc: 'Quan sát cột Chờ xử lý ở bên trái; các phiếu có nhãn Khẩn cấp hoặc cảnh báo SLA cần được tiếp nhận trước.',
                        cue: 'Lọc nhanh theo tòa nhà hoặc mức độ ưu tiên'
                    },
                    {
                        title: 'Tiếp nhận & Phân công kỹ thuật viên',
                        desc: 'Nhấn Tiếp nhận & Sửa trên thẻ phiếu, chọn kỹ thuật viên phụ trách từ danh sách thực tế của hệ thống để chuyển sang cột Đang sửa.',
                        cue: 'Có thể tạo phiếu mới cho cư dân bằng nút trên đầu trang'
                    },
                    {
                        title: 'Trao đổi bình luận & cập nhật hoàn thành',
                        desc: 'Mở chi tiết phiếu để xem ảnh/video hiện trường, gửi bình luận đồng bộ hai chiều với cư dân và chuyển sang Hoàn thành sau khi nghiệm thu.',
                        cue: 'Admin có thêm nút Xóa phiếu với hộp thoại xác nhận an toàn'
                    }
                ],
                tip: 'Kỹ thuật viên chỉ nhìn thấy các phiếu thuộc phạm vi bảo trì kỹ thuật; mọi bình luận và chuyển cột được lưu ngay xuống Supabase.'
            };
        }

        // 5. Hóa đơn & VietQR
        if (p.indexOf('/hoadon') === 0) {
            return {
                title: 'Hóa đơn & Đối soát VietQR',
                goal: 'Chốt chỉ số điện nước bậc thang, phát hành hóa đơn VietQR hàng loạt và xác nhận đối soát thanh toán.',
                steps: [
                    {
                        title: 'Lọc hóa đơn theo trạng thái thanh toán',
                        desc: 'Dùng các chip Tất cả, Chờ đối soát, Chưa thanh toán, Quá hạn và Đã thanh toán để tập trung vào các hóa đơn cần thu.',
                        cue: 'Nên ưu tiên kiểm tra mục Chờ đối soát và Quá hạn'
                    },
                    {
                        title: 'Nhập chỉ số điện nước & phát hành hàng loạt',
                        desc: 'Mở bảng Nhập chỉ số Excel để điền số điện/nước mới cho từng phòng hoặc nạp file CSV mẫu. Hệ thống sẽ khóa nút lưu nếu phát hiện chỉ số mới nhỏ hơn chỉ số cũ.',
                        cue: 'Tự động tính bậc thang theo biểu giá tại Cài đặt hệ thống'
                    },
                    {
                        title: 'Xem mã VietQR & duyệt đối soát',
                        desc: 'Nhấn Xem QR để kiểm tra mã chuyển khoản động đúng số tiền/nội dung. Khi cư dân đã chuyển khoản, bấm Duyệt thanh toán và chọn kênh nhận tiền.',
                        cue: 'Trạng thái Đã thanh toán đồng bộ ngay sang App cư dân'
                    }
                ],
                tip: 'Nếu cần xuất báo cáo kế toán, dùng nút Xuất CSV ngay trên thanh công cụ để tải toàn bộ danh sách hóa đơn kỳ hiện tại.'
            };
        }

        // 6. Hợp đồng & Cư dân
        if (p.indexOf('/hopdong') === 0) {
            return {
                title: 'Hợp đồng & Cư dân',
                goal: 'Tra cứu hồ sơ cư dân, quản lý thời hạn hợp đồng lưu trú, xuất bản in PDF và xem trước quyết toán trả phòng.',
                steps: [
                    {
                        title: 'Tìm kiếm nhanh hợp đồng hoặc cư dân',
                        desc: 'Nhập mã hợp đồng (VD: HD-2026-0305), số phòng hoặc họ tên cư dân vào ô tìm kiếm để lọc tức thì.',
                        cue: 'Hỗ trợ tìm kiếm tiếng Việt không dấu'
                    },
                    {
                        title: 'Xem chi tiết & xuất bản in PDF',
                        desc: 'Nhấn vào nút Xem / In PDF trên dòng hợp đồng để đối chiếu điều khoản, tiền cọc và danh mục tài sản bàn giao.',
                        cue: 'Bản in PDF tự lấy thông tin tòa nhà từ trang Cấu hình'
                    },
                    {
                        title: 'Xem trước Quyết toán trả phòng',
                        desc: 'Dùng nút Quyết toán trên từng hợp đồng để xem trước bảng tổng hợp tiền cọc, công nợ còn lại và khấu trừ tài sản trước khi chốt trả phòng.',
                        cue: 'Chế độ xem trước không làm thay đổi dữ liệu hợp đồng'
                    }
                ],
                tip: 'Cư dân chỉ được kích hoạt đầy đủ tính năng Hóa đơn, Chia tiền và Ghi chỉ số khi có hợp đồng ở trạng thái đang hiệu lực.'
            };
        }

        // 7. Thông báo & Sự kiện
        if (p.indexOf('/thongbao') === 0) {
            if (role === 'KyThuat') {
                return {
                    title: 'Thông báo tòa nhà (Chỉ xem)',
                    goal: 'Cập nhật lịch cắt điện/nước, thông báo bảo trì định kỳ và lịch sự kiện chung của tòa nhà.',
                    steps: [
                        {
                            title: 'Đọc bản tin vận hành công khai',
                            desc: 'Theo dõi các thông báo mới nhất từ Ban Quản lý liên quan đến lịch bảo trì và vận hành khu nhà.',
                            cue: 'Thông báo cá nhân của cư dân được ẩn tuyệt đối'
                        },
                        {
                            title: 'Kiểm tra lịch sự kiện tòa nhà',
                            desc: 'Xem thời gian và địa điểm tổ chức sự kiện để chủ động phối hợp kiểm tra hạ tầng điện nước trước giờ diễn ra.',
                            cue: 'Chế độ chỉ xem dành cho Kỹ thuật viên'
                        }
                    ],
                    tip: 'Bạn có thể nhấn Ctrl+K để chuyển nhanh giữa Thông báo, Sơ đồ thiết bị và Bảng Kanban.'
                };
            }
            return {
                title: 'Thông báo & Sự kiện',
                goal: 'Phát thông báo chính thức đến toàn khu, theo tòa nhà hoặc cá nhân và quản lý lịch sự kiện cư dân.',
                steps: [
                    {
                        title: 'Tạo bản tin thông báo mới',
                        desc: 'Nhấn nút Tạo thông báo, nhập tiêu đề, nội dung rõ ràng và chọn đúng phạm vi người nhận (Toàn hệ thống, Tòa nhà hoặc Cá nhân).',
                        cue: 'Bản tin phạm vi Cá nhân được bảo mật chỉ hiển thị cho đúng người nhận'
                    },
                    {
                        title: 'Theo dõi danh sách sự kiện & lượt đăng ký',
                        desc: 'Kiểm tra các sự kiện cộng đồng đang mở và số lượng cư dân đã xác nhận tham gia (RSVP) từ ứng dụng.',
                        cue: 'Dữ liệu đồng bộ tức thì với mục Bảng tin của cư dân'
                    },
                    {
                        title: 'Gỡ bỏ thông báo hết hiệu lực',
                        desc: 'Sử dụng nút Xóa kèm hộp thoại xác nhận để dọn các bản tin thử nghiệm hoặc thông báo đã qua thời hạn.',
                        cue: 'Hành động xóa yêu cầu xác nhận 2 bước'
                    }
                ],
                tip: 'Tránh gửi bản tin thử nghiệm ở phạm vi Toàn hệ thống; hãy chọn phạm vi Cá nhân khi cần kiểm thử nội dung.'
            };
        }

        // 8. Xử phạt & Chống spam
        if (p.indexOf('/spampenalty') === 0) {
            return {
                title: 'Xử phạt & Chống spam',
                goal: 'Kiểm soát hành vi gửi tin nhắn hoặc gọi điện gây phiền nhiễu và quản lý thời hạn hạn chế tài khoản.',
                steps: [
                    {
                        title: 'Rà soát danh sách tài khoản bị hạn chế',
                        desc: 'Xem rõ phạm vi hạn chế (Nhắn tin Chat hoặc Cuộc gọi), lý do xử phạt và thời điểm tự động hết hạn.',
                        cue: 'Tự động kiểm tra trên cả API Chat và WebRTC Call'
                    },
                    {
                        title: 'Áp dụng chế tài tạm thời khi có vi phạm',
                        desc: 'Chọn tài khoản vi phạm, phạm vi khóa, thời lượng (VD: 1 giờ, 24 giờ) và ghi rõ lý do minh bạch.',
                        cue: 'Hệ thống tự gửi thông báo cá nhân tới tài khoản bị hạn chế'
                    },
                    {
                        title: 'Gỡ khóa sớm khi cần thiết',
                        desc: 'Nhấn nút Gỡ khóa sớm trên dòng đang hiệu lực và xác nhận trong hộp thoại để khôi phục quyền truy cập ngay lập tức.',
                        cue: 'Lưu đầy đủ nhật ký người thực hiện và thời gian gỡ'
                    }
                ],
                tip: 'Mọi thao tác khóa hoặc gỡ khóa có hiệu lực ngay ở lượt gọi API tiếp theo của người dùng.'
            };
        }

        // 9. Cài đặt hệ thống & Ngân hàng
        if (p.indexOf('/cauhinh') === 0 || p.indexOf('/hethong') === 0) {
            return {
                title: 'Cài đặt hệ thống & Ngân hàng',
                goal: 'Quản lý tập trung thông tin tòa nhà, tài khoản VietQR, biểu giá điện nước bậc thang, quy chuẩn SLA và kiểm tra sức khỏe dịch vụ.',
                steps: [
                    {
                        title: 'Tab 1 — Cập nhật thông tin tòa nhà & ngày chốt kỳ',
                        desc: 'Chỉnh sửa tên đơn vị vận hành, địa chỉ, hotline và ngày chốt chỉ số điện nước hàng tháng. Thông tin này tự động hiển thị trên hợp đồng và hóa đơn.',
                        cue: 'Thanh nhắc "Chưa lưu" tự hiện ngay khi bạn sửa bất kỳ ô nào'
                    },
                    {
                        title: 'Tab 2 — Cấu hình VietQR & biểu giá bậc thang',
                        desc: 'Kiểm tra ngân hàng thụ hưởng, số tài khoản (chỉ Admin được sửa), xem trước mã VietQR động và điều chỉnh biểu giá Điện 4 bậc / Nước 3 bậc.',
                        cue: 'Bấm "Sao chép STK" để sao chép nhanh số tài khoản'
                    },
                    {
                        title: 'Tab 3 — Thiết lập SLA sự cố & chính sách đăng ký',
                        desc: 'Cấu hình số giờ cam kết xử lý theo từng mức độ ưu tiên (Khẩn cấp, Cao, Trung bình, Thấp) và giới hạn dung lượng ảnh chat.',
                        cue: 'Dùng "Hủy thay đổi" trên thanh nhắc nếu muốn hoàn tác nhanh'
                    },
                    {
                        title: 'Tab 4 — Kiểm tra kết nối dịch vụ (Health Check)',
                        desc: 'Chuyển sang tab 4. Trạng thái hệ thống và bấm Kiểm tra kết nối để đo độ trễ thực tế tới PostgreSQL, Storage, SignalR và Gemini AI.',
                        cue: 'Nhấn F5 vẫn giữ nguyên tab đang đứng'
                    }
                ],
                tip: 'Quản lý (QuanLy) có thể sửa thông tin tòa nhà, biểu giá và SLA, nhưng tài khoản ngân hàng thụ hưởng VietQR được khóa chỉ dành riêng cho Admin.'
            };
        }

        // 10. Cổng Cư dân trên Web (/CuDan/*)
        if (p.indexOf('/cudan') === 0) {
            return {
                title: 'Cổng tiện ích Cư dân',
                goal: 'Theo dõi hóa đơn VietQR, chia tiền phòng ở ghép, ghi chỉ số điện nước, báo sự cố và sử dụng các tiện ích nội khu.',
                steps: [
                    {
                        title: 'Chọn phân hệ cần thao tác trên thanh menu trái',
                        desc: 'Truy cập nhanh Hóa đơn, Chia tiền phòng, AI Quét công tơ, Vé khách IoT, Chợ đồ cũ SV, Báo sự cố hoặc Thông báo.',
                        cue: 'Chỉ hiển thị dữ liệu thuộc phòng của bạn (bảo mật RBAC)'
                    },
                    {
                        title: 'Thanh toán & đối soát minh bạch',
                        desc: 'Tại mục Hóa đơn hoặc Chia tiền, quét mã VietQR chuẩn NAPAS 247 đã điền sẵn số tiền và nội dung chuyển khoản.',
                        cue: 'Kiểm tra chi tiết từng bậc điện nước trước khi chuyển'
                    },
                    {
                        title: 'Gửi yêu cầu hỗ trợ hoặc hỏi Trợ lý AI',
                        desc: 'Mở Báo sự cố để gửi ảnh/mô tả hỏng hóc cho kỹ thuật viên, hoặc bấm nút AI Copilot góc trên phải để tra cứu nhanh.',
                        cue: 'Mọi thao tác gửi dữ liệu đều có xác nhận rõ ràng'
                    }
                ],
                tip: 'Bạn có thể chuyển đổi chế độ Sáng / Tối ở góc trên bên phải hoặc dùng tổ hợp Ctrl+K để nhảy nhanh giữa các mục.'
            };
        }

        // Fallback chuẩn cho các trang khác
        return {
            title: (document.querySelector('.page-title-box h5')?.textContent || 'Hướng dẫn sử dụng SmartStay').trim(),
            goal: 'Hướng dẫn thao tác nhanh các công cụ chính trên thanh điều hướng của SmartStay.',
            steps: [
                {
                    title: 'Điều hướng bằng thanh bên hoặc Ctrl+K',
                    desc: 'Chọn phân hệ mong muốn ở menu bên trái hoặc nhấn Ctrl+K (⌘K) để tìm và mở nhanh trang cần dùng.',
                    cue: 'Danh sách trang tự động lọc đúng quyền tài khoản'
                },
                {
                    title: 'Mở Trợ lý AI Copilot theo ngữ cảnh trang',
                    desc: 'Nhấn nút AI Copilot trên thanh trên cùng để hỏi đáp trực tiếp về số liệu hoặc đối tượng đang hiển thị.',
                    cue: 'AI hỗ trợ 3 chế độ: Tự động, Phân tích sâu, Tóm tắt nhanh'
                },
                {
                    title: 'Tùy chỉnh giao diện Sáng / Tối & Tài khoản',
                    desc: 'Dùng nút Mặt trăng/Mặt trời để đổi giao diện và bấm Avatar góc phải để xem hồ sơ hoặc đăng xuất an toàn.',
                    cue: 'Trạng thái giao diện tự lưu cho lần truy cập sau'
                }
            ],
            tip: 'Nhấn phím Esc bất kỳ lúc nào để đóng nhanh hộp thoại, Command Palette hoặc bảng hướng dẫn.'
        };
    }

    function initPageGuide() {
        var trigger = document.getElementById('ssPageGuideBtn');
        var backdrop = document.getElementById('ssPageGuideBackdrop');
        if (!backdrop) return;

        var roleEl = document.getElementById('ssGuideRole');
        var titleEl = document.getElementById('ssGuideTitle');
        var goalEl = document.getElementById('ssGuideGoal');
        var stepCounterEl = document.getElementById('ssGuideStepCounter');
        var progressFillEl = document.getElementById('ssGuideProgressFill');
        var stepsListEl = document.getElementById('ssGuideSteps');
        var tipEl = document.getElementById('ssGuideTip');
        var prevBtn = document.getElementById('ssGuidePrevBtn');
        var nextBtn = document.getElementById('ssGuideNextBtn');
        var closeBtn = document.getElementById('ssGuideCloseBtn');

        var currentGuide = null;
        var activeStep = 0;
        var isOpen = false;
        var prevFocus = null;

        function esc(s) {
            return String(s || '').replace(/[&<>"]/g, function (c) {
                return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c];
            });
        }

        function renderSteps() {
            if (!currentGuide) return;
            var total = currentGuide.steps.length;
            if (activeStep < 0) activeStep = 0;
            if (activeStep >= total) activeStep = total - 1;

            if (stepCounterEl) stepCounterEl.textContent = 'Bước ' + (activeStep + 1) + ' / ' + total;
            if (progressFillEl) progressFillEl.style.width = Math.round(((activeStep + 1) / Math.max(1, total)) * 100) + '%';

            if (stepsListEl) {
                stepsListEl.innerHTML = currentGuide.steps.map(function (st, idx) {
                    var cls = 'ss-guide-step' + (idx === activeStep ? ' is-active' : (idx < activeStep ? ' is-done' : ''));
                    var numContent = idx < activeStep
                        ? '<i class="bi bi-check-lg" aria-hidden="true"></i>'
                        : ('0' + (idx + 1)).slice(-2);
                    var cueHtml = st.cue ? '<span class="ss-guide-step-cue">' + esc(st.cue) + '</span>' : '';
                    return '<li><button type="button" class="' + cls + '" data-step-idx="' + idx + '" aria-current="' + (idx === activeStep ? 'step' : 'false') + '">' +
                        '<span class="ss-guide-num">' + numContent + '</span>' +
                        '<span class="ss-guide-step-cnt">' +
                            '<div class="ss-guide-step-title">' + esc(st.title) + '</div>' +
                            '<div class="ss-guide-step-desc">' + esc(st.desc) + '</div>' +
                            cueHtml +
                        '</span>' +
                    '</button></li>';
                }).join('');

                stepsListEl.querySelectorAll('.ss-guide-step').forEach(function (btn) {
                    btn.addEventListener('click', function () {
                        var idx = parseInt(btn.getAttribute('data-step-idx') || '0', 10);
                        activeStep = isNaN(idx) ? 0 : idx;
                        renderSteps();
                    });
                });
            }

            if (prevBtn) prevBtn.disabled = activeStep === 0;
            if (nextBtn) {
                nextBtn.textContent = activeStep >= total - 1 ? 'Đã hiểu' : 'Bước tiếp theo';
            }
        }

        function openGuide() {
            var role = getCurrentRole();
            currentGuide = resolveGuide(window.location.pathname, window.location.search, window.location.hash, role);
            activeStep = 0;

            if (roleEl) roleEl.textContent = roleDisplay(role);
            if (titleEl) titleEl.textContent = 'Hướng dẫn: ' + currentGuide.title;
            if (goalEl) goalEl.textContent = currentGuide.goal;
            if (tipEl) tipEl.innerHTML = '<strong>Lưu ý vận hành:</strong> ' + esc(currentGuide.tip);

            renderSteps();

            prevFocus = document.activeElement;
            isOpen = true;
            backdrop.hidden = false;
            backdrop.classList.add('is-open');
            if (trigger) trigger.setAttribute('aria-expanded', 'true');
            requestAnimationFrame(function () {
                if (closeBtn) closeBtn.focus({ preventScroll: true });
            });
        }

        function closeGuide() {
            if (!isOpen) return;
            isOpen = false;
            backdrop.classList.remove('is-open');
            if (trigger) trigger.setAttribute('aria-expanded', 'false');
            setTimeout(function () {
                if (!isOpen) backdrop.hidden = true;
            }, 220);
            if (prevFocus && typeof prevFocus.focus === 'function') {
                prevFocus.focus({ preventScroll: true });
            }
        }

        if (trigger) trigger.addEventListener('click', openGuide);
        if (closeBtn) closeBtn.addEventListener('click', closeGuide);
        if (prevBtn) {
            prevBtn.addEventListener('click', function () {
                if (activeStep > 0) {
                    activeStep--;
                    renderSteps();
                }
            });
        }
        if (nextBtn) {
            nextBtn.addEventListener('click', function () {
                if (!currentGuide) return;
                if (activeStep < currentGuide.steps.length - 1) {
                    activeStep++;
                    renderSteps();
                } else {
                    closeGuide();
                }
            });
        }

        backdrop.addEventListener('click', function (e) {
            if (e.target === backdrop) closeGuide();
        });

        document.addEventListener('keydown', function (e) {
            if (e.key === 'Escape' && isOpen) {
                e.preventDefault();
                closeGuide();
            }
        });

        window.SmartStayPageGuide = {
            open: openGuide,
            close: closeGuide,
            resolve: resolveGuide
        };
    }

    document.addEventListener('DOMContentLoaded', initPageGuide);
})();

-- =================================================================================
-- SMARTSTAY - MẠNG XÃ HỘI CƯ DÂN (KẾT BẠN, CHAT NHÓM, GỬI ẢNH) & XỬ PHẠT SPAM LINH HOẠT
-- An toàn tuyệt đối (idempotent, không DROP TABLE, không ảnh hưởng dữ liệu hiện có)
-- =================================================================================

-- 1. Bảng friendships (Kết bạn & Chặn giữa cư dân)
CREATE TABLE IF NOT EXISTS public.friendships (
    id BIGSERIAL PRIMARY KEY,
    requester_id INT NOT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE,
    addressee_id INT NOT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE,
    status VARCHAR(20) NOT NULL DEFAULT 'pending', -- pending | accepted | rejected | blocked
    blocked_by_id INT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT ck_friendships_not_self CHECK (requester_id <> addressee_id)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_friendships_pair
    ON public.friendships (LEAST(requester_id, addressee_id), GREATEST(requester_id, addressee_id));
CREATE INDEX IF NOT EXISTS ix_friendships_users
    ON public.friendships (requester_id, addressee_id, status);

-- 2. Bảng chat_rooms (Phòng chat 1-1 và Nhóm chat nhiều cư dân)
CREATE TABLE IF NOT EXISTS public.chat_rooms (
    id BIGSERIAL PRIMARY KEY,
    room_type VARCHAR(16) NOT NULL DEFAULT 'direct', -- direct | group
    name VARCHAR(120) NULL,
    avatar_url TEXT NULL,
    direct_key VARCHAR(64) NULL,
    created_by INT NOT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_chat_rooms_direct_key
    ON public.chat_rooms (direct_key) WHERE direct_key IS NOT NULL;

-- 3. Bảng chat_room_members (Thành viên phòng chat)
CREATE TABLE IF NOT EXISTS public.chat_room_members (
    room_id BIGINT NOT NULL REFERENCES public.chat_rooms(id) ON DELETE CASCADE,
    user_id INT NOT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE,
    role VARCHAR(16) NOT NULL DEFAULT 'member', -- owner | member
    joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_read_at TIMESTAMPTZ NULL,
    PRIMARY KEY (room_id, user_id)
);

CREATE INDEX IF NOT EXISTS ix_chat_room_members_user
    ON public.chat_room_members (user_id);

-- 4. Bảng chat_messages (Tin nhắn chữ, ảnh, sự kiện cuộc gọi)
CREATE TABLE IF NOT EXISTS public.chat_messages (
    id BIGSERIAL PRIMARY KEY,
    room_id BIGINT NOT NULL REFERENCES public.chat_rooms(id) ON DELETE CASCADE,
    sender_id INT NOT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE RESTRICT,
    message_type VARCHAR(16) NOT NULL DEFAULT 'text', -- text | image | call | system
    content TEXT NULL,
    media_url TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_chat_messages_room_created
    ON public.chat_messages (room_id, created_at DESC, id DESC);

-- 5. Bảng user_spam_penalties (Xử phạt spam linh hoạt do Admin quản lý)
CREATE TABLE IF NOT EXISTS public.user_spam_penalties (
    id BIGSERIAL PRIMARY KEY,
    user_id INT NOT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE,
    scope VARCHAR(16) NOT NULL, -- chat | call | all
    duration_preset VARCHAR(24) NOT NULL, -- 1h | 6h | 24h | 3d | 7d | custom | permanent
    custom_hours INT NULL,
    is_permanent BOOLEAN NOT NULL DEFAULT FALSE,
    locked_until TIMESTAMPTZ NULL,
    reason TEXT NOT NULL,
    issued_by INT NOT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE RESTRICT,
    issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    revoked_at TIMESTAMPTZ NULL,
    revoked_by INT NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE SET NULL,
    revoke_note TEXT NULL,
    incident_id INT NULL REFERENCES "PhieuSuCo"("MaPhieuSuCo") ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS ix_user_spam_penalties_active
    ON public.user_spam_penalties (user_id, scope, revoked_at, is_permanent, locked_until);

-- 6. Supabase Storage bucket 'chat-media' cho ảnh gửi trong chat cư dân
DO $$
BEGIN
    INSERT INTO storage.buckets (id, name, public)
    VALUES ('chat-media', 'chat-media', true)
    ON CONFLICT (id) DO UPDATE SET public = true;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

DO $$
DECLARE
    tbl TEXT;
BEGIN
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
        public.friendships,
        public.chat_rooms,
        public.chat_room_members,
        public.chat_messages,
        public.user_spam_penalties
    TO anon, authenticated, service_role;

    GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated, service_role;

    FOREACH tbl IN ARRAY ARRAY['friendships', 'chat_rooms', 'chat_room_members', 'chat_messages', 'user_spam_penalties']
    LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY;', tbl);
        EXECUTE format('DROP POLICY IF EXISTS "AllowAll_%s" ON public.%I;', tbl, tbl);
        EXECUTE format('CREATE POLICY "AllowAll_%s" ON public.%I FOR ALL TO anon, authenticated USING (true) WITH CHECK (true);', tbl, tbl);
        BEGIN
            EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I;', tbl);
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
    END LOOP;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

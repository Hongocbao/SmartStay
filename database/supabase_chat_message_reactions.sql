-- SmartStay: Chat Message Emoji Reactions (u477)
-- Lưu bền vững cảm xúc (emoji reactions) của tin nhắn trong Bạn bè & Nhắn tin.
-- Chạy an toàn nhiều lần (idempotent).

CREATE TABLE IF NOT EXISTS public.chat_message_reactions (
    id BIGSERIAL PRIMARY KEY,
    message_id BIGINT NOT NULL REFERENCES public.chat_messages(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL,
    emoji VARCHAR(32) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT ux_chat_message_reactions_msg_user_emoji UNIQUE (message_id, user_id, emoji)
);

CREATE INDEX IF NOT EXISTS ix_chat_message_reactions_message_id
    ON public.chat_message_reactions (message_id);

CREATE INDEX IF NOT EXISTS ix_chat_message_reactions_user_id
    ON public.chat_message_reactions (user_id);

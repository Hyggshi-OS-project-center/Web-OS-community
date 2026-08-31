-- ============================================================
-- Fix corrupt migration: clean update_profile + change_password
-- ============================================================

-- Fix update_profile
drop function if exists public.update_profile(uuid, text, text);

create or replace function public.update_profile(
    p_user_id uuid,
    p_bio text default null,
    p_color text default null
)
returns json
language plpgsql
security definer
as $$
declare
    v_user public.profiles;
begin
    select * into v_user from public.profiles where id = p_user_id;

    if v_user.id is null then
        return json_build_object('success', false, 'error', 'User not found');
    end if;

    if p_bio is not null and char_length(p_bio) > 160 then
        return json_build_object('success', false, 'error', 'Bio must be 160 characters or less');
    end if;

    if p_color is not null and p_color !~ '^#[0-9A-Fa-f]{6}$' then
        return json_build_object('success', false, 'error', 'Invalid color format (use #RRGGBB)');
    end if;

    update public.profiles
    set
        bio = coalesce(p_bio, v_user.bio),
        color = coalesce(p_color, v_user.color),
        updated_at = now()
    where id = p_user_id
    returning * into v_user;

    return json_build_object(
        'success', true,
        'user', json_build_object(
            'id', v_user.id,
            'username', v_user.username,
            'color', v_user.color,
            'avatar_url', v_user.avatar_url,
            'cover_url', v_user.cover_url,
            'bio', v_user.bio,
            'is_admin', v_user.is_admin,
            'created_at', v_user.created_at
        )
    );
end;
$$;

grant execute on function public.update_profile(uuid, text, text) to anon, authenticated;

-- Add change_password
drop function if exists public.change_password(uuid, text, text);

create or replace function public.change_password(
    p_user_id uuid,
    p_current_password text,
    p_new_password text
)
returns json
language plpgsql
security definer
as $$
declare
    v_user public.profiles;
begin
    select * into v_user from public.profiles where id = p_user_id;

    if v_user.id is null then
        return json_build_object('success', false, 'error', 'User not found');
    end if;

    if v_user."Pass" != crypt(p_current_password, v_user."Pass") then
        return json_build_object('success', false, 'error', 'Current password is incorrect');
    end if;

    if p_new_password is null or char_length(p_new_password) < 6 then
        return json_build_object('success', false, 'error', 'New password must be at least 6 characters');
    end if;

    update public.profiles
    set "Pass" = crypt(p_new_password, gen_salt('bf', 10)),
        updated_at = now()
    where id = p_user_id;

    return json_build_object('success', true, 'message', 'Password updated successfully');
end;
$$;

grant execute on function public.change_password(uuid, text, text) to anon, authenticated;

notify pgrst, 'reload schema';

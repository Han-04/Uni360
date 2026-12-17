import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const fields = 'user_id,employee_id,full_name,phone,is_active,created_at';
const pageSize = 20;
const maxAvatarBytes = 5 * 1024 * 1024;
const json = (value: unknown, status = 200) => Response.json(value, {
  status, headers: { ...cors, 'Cache-Control': 'no-store' },
});
const fail = (message: string, status: number) => json({ error: message }, status);

function avatarType(bytes: Uint8Array): [string, string] | null {
  const matches = (offset: number, signature: number[]) =>
    signature.every((byte, index) => bytes[offset + index] === byte);
  if (matches(0, [255, 216, 255])) return ['jpg', 'image/jpeg'];
  if (matches(0, [137, 80, 78, 71, 13, 10, 26, 10])) return ['png', 'image/png'];
  if (matches(0, [82, 73, 70, 70]) && matches(8, [87, 69, 66, 80])) return ['webp', 'image/webp'];
  return null;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  if (request.method !== 'POST') return fail('Method not allowed.', 405);

  const token = request.headers.get('Authorization')?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return fail('Sign in to continue.', 401);
  const client = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const { data: identity, error: authError } = await client.auth.getUser(token);
    if (authError || !identity.user) return fail('Sign in to continue.', 401);
    const { data: actor, error: actorError } = await client.from('account')
      .select('full_name,role,is_active').eq('user_id', identity.user.id).maybeSingle();
    if (actorError) throw actorError;
    if (!actor?.is_active || (actor.role !== 'super_administrator' && actor.role !== 'administrator')) {
      return fail('An active administrator account is required.', 403);
    }

    const multipart = request.headers.get('Content-Type')?.startsWith('multipart/form-data');
    const input = await (multipart
      ? request.formData().then((form) => Object.fromEntries(form.entries()))
      : request.json()).catch(() => null);
    if (!input || typeof input !== 'object' || Array.isArray(input)) return fail('Invalid request.', 400);

    const requestedRole = typeof input.targetRole === 'string' ? input.targetRole.trim().toLowerCase() : '';
    let targetRole: 'administrator' | 'worker' | 'reporter';
    if (requestedRole === 'reporter') {
      targetRole = 'reporter';
    } else if (actor.role === 'super_administrator') {
      if (requestedRole === 'worker') {
        targetRole = 'worker';
      } else if (!requestedRole || requestedRole === 'administrator') {
        targetRole = 'administrator';
      } else {
        return fail('Invalid target role.', 400);
      }
    } else {
      if (requestedRole && requestedRole !== 'worker') {
        return fail('Only super administrators can manage administrator accounts.', 403);
      }
      targetRole = 'worker';
    }
    if (multipart && (input.action !== 'edit' || !(input.avatar instanceof File))) {
      return fail('Choose a profile avatar to upload.', 400);
    }
    if (['edit', 'deactivate', 'activate', 'delete'].includes(input.action) &&
        (typeof input.id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(input.id))) {
      return fail('Invalid account identifier.', 400);
    }

    if (input.action === 'list') {
      const search = typeof input.search === 'string' ? input.search.trim().slice(0, 120) : '';
      const page = Number.isInteger(input.page) && input.page >= 0 && input.page <= 10000 ? input.page : 0;
      if (targetRole === 'reporter') {
        const { data, error } = await client.rpc('list_reporter_accounts', {
          search_text: search, page_number: page,
          active_filter: input.status === 'active' ? true : input.status === 'inactive' ? false : null,
          sort_order: ['name_asc', 'name_desc', 'oldest', 'newest'].includes(input.sort) ? input.sort : 'name_asc',
        });
        if (error) throw error;
        return json(data);
      }
      let query = client.from('account').select(fields).eq('role', targetRole);
      if (input.status === 'active') query = query.eq('is_active', true);
      else if (input.status === 'inactive') query = query.eq('is_active', false);
      if (search) {
        const pattern = `%${search.replace(/[\\%_*]/g, '\\$&')}%`;
        const quoted = JSON.stringify(pattern);
        query = query.or(`full_name.ilike.${quoted},employee_id.ilike.${quoted}`);
      }
      const { data, error } = await query.order('full_name').order('user_id')
        .range(page * pageSize, (page + 1) * pageSize);
      if (error) throw error;
      return json({ actor, targetRole, rows: data.slice(0, pageSize), hasNext: data.length > pageSize });
    }

    if (input.action === 'delete') {
      if (targetRole !== 'reporter') return fail('Choose a reporter account.', 400);
      const { error } = await client.rpc('delete_reporter_account', { target: input.id });
      if (error?.code === '23503') return fail('This reporter has records that must be retained. Deactivate the account instead.', 409);
      if (error?.code === 'P0001') return fail(error.message, 404);
      if (error) throw error;
      return json({ ok: true });
    }

    if (input.action === 'deactivate' || input.action === 'activate') {
      const { data, error } = await client.from('account').update({ is_active: input.action === 'activate' })
        .eq('user_id', input.id).eq('role', targetRole).select('user_id').maybeSingle();
      if (error) throw error;
      return data ? json({ ok: true }) : fail('Account not found in your scope.', 404);
    }

    if (input.action !== 'create' && input.action !== 'edit') return fail('Unknown action.', 400);
    const full_name = typeof input.name === 'string' ? input.name.trim() : '';
    const employee_id = typeof input.employeeId === 'string' ? input.employeeId.trim().toUpperCase() : '';
    const phone = typeof input.phone === 'string' ? input.phone.trim() : '';
    if (full_name.length < 2 || full_name.length > 120 || !/^[A-Z0-9-]{1,40}$/.test(employee_id) ||
        (phone && !/^\+?[0-9 ()-]{8,20}$/.test(phone))) {
      return fail('Check the full name, employee ID and phone number.', 400);
    }
    const contact = { full_name, employee_id, phone };
    const roster = input.guardRoster;
    if (roster !== undefined) {
      if (input.action !== 'create' || targetRole !== 'worker') {
        return fail('A guard roster can only be set when creating a worker.', 400);
      }
      if (!roster || ![0, 8, 16].includes(roster.startHour) ||
          !Number.isInteger(roster.workdays) || roster.workdays < 1 || roster.workdays > 127) {
        return fail('Choose a valid shift and one to five repeating workdays.', 400);
      }
      if (roster.workdays.toString(2).replaceAll('0', '').length > 5) {
        return fail('A guard can work at most 35 hours per week.', 400);
      }
    }
    if (input.action === 'edit') {
      const avatar = multipart ? input.avatar as File : null;
      const changeAvatar = avatar !== null || input.removeAvatar === true;
      let previous: string | null = null;
      let uploaded: string | null = null;
      const photos = client.storage.from('account-photos');

      if (changeAvatar) {
        if (targetRole !== 'worker') return fail('Only worker avatars can be managed here.', 403);
        const { data: account, error } = await client.from('account')
          .select('profile_photo_path').eq('user_id', input.id).eq('role', targetRole).maybeSingle();
        if (error) throw error;
        if (!account) return fail('Account not found in your scope.', 404);
        previous = account.profile_photo_path;

        if (avatar) {
          if (avatar.size === 0 || avatar.size > maxAvatarBytes) {
            return fail('Choose a photo up to 5 MB.', 400);
          }
          const bytes = new Uint8Array(await avatar.arrayBuffer());
          const type = avatarType(bytes);
          if (!type) return fail('Choose a JPG, PNG or WebP photo.', 400);
          const [extension, contentType] = type;
          uploaded = `${input.id}/${crypto.randomUUID()}.${extension}`;
          const { error: uploadError } = await photos.upload(uploaded, bytes, {
            contentType, cacheControl: '0', upsert: false,
          });
          if (uploadError) throw uploadError;
        }
      }

      let update = client.from('account')
        .update(changeAvatar ? { ...contact, profile_photo_path: uploaded } : contact)
        .eq('user_id', input.id).eq('role', targetRole);
      if (changeAvatar) {
        update = previous === null
          ? update.is('profile_photo_path', null)
          : update.eq('profile_photo_path', previous);
      }
      const { data, error } = await update.select('user_id').maybeSingle();
      if (uploaded && (error?.code === '23505' || (!error && !data))) {
        // These responses establish that the upload was never attached.
        const { error: cleanupError } = await photos.remove([uploaded]);
        if (cleanupError) console.error('Unused avatar cleanup failed', cleanupError.name);
      }
      if (error?.code === '23505') return fail('That employee ID is already in use.', 409);
      if (error) throw error;
      if (!data) return changeAvatar
        ? fail('The worker profile changed. Close the form and try again.', 409)
        : fail('Account not found in your scope.', 404);
      if (changeAvatar && previous?.startsWith(`${input.id}/`)) {
        const { data: current, error: readError } = await client.from('account')
          .select('profile_photo_path').eq('user_id', input.id).maybeSingle();
        if (!readError && current && current.profile_photo_path !== previous) {
          const { error: cleanupError } = await photos.remove([previous]);
          if (cleanupError) console.error('Previous avatar cleanup failed', cleanupError.name);
        }
      }
      return json({ ok: true });
    }

    const email = typeof input.email === 'string' ? input.email.trim().toLowerCase() : '';
    const password = typeof input.password === 'string' ? input.password : '';
    if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || password.length < 12 || password.length > 72) {
      return fail('Enter a valid email and a temporary password of 12–72 characters.', 400);
    }
    if (targetRole === 'reporter' && !/^[^\s@]+@(?:student\.)?tarc\.edu\.my$/.test(email)) {
      return fail('Enter a TAR UMT campus email.', 400);
    }
    const { data: created, error: createError } = await client.auth.admin.createUser({
      email, password, email_confirm: targetRole !== 'reporter',
    });
    if (createError || !created.user) {
      if (createError?.code === 'email_exists' || createError?.code === 'user_already_exists') {
        return fail('That email is already in use.', 409);
      }
      return fail('Could not create the sign-in. Check the email and password requirements.', 400);
    }
    const userId = created.user.id;
    const { error: insertError } = roster
      ? await client.rpc('create_guard_account_with_roster', {
        administrator_id: identity.user.id,
        guard_id: userId,
        employee_number: employee_id,
        guard_name: full_name,
        guard_phone: phone,
        start_hour: roster.startHour,
        workdays: roster.workdays,
      })
      : await client.from('account').insert({ ...contact, user_id: userId, role: targetRole });
    if (insertError) {
      const { error: cleanupError } = await client.auth.admin.deleteUser(userId);
      if (cleanupError) {
        console.error('Account creation cleanup failed', userId, cleanupError.code);
        return fail('Creation could not be confirmed. Contact the project owner before retrying.', 500);
      }
      if (insertError.code === '23505') return fail('That employee ID is already in use.', 409);
      if (roster && insertError.code === '23514') return fail(insertError.message, 400);
      throw insertError;
    }
    if (targetRole === 'reporter') {
      const publicClient = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
        auth: { persistSession: false, autoRefreshToken: false },
      });
      const { error } = await publicClient.auth.resend({
        type: 'signup', email,
        options: { emailRedirectTo: 'com.example.uni360://auth/callback?uni360_confirm=1' },
      });
      return json({ ok: true, notice: error
        ? 'Reporter created. The confirmation email could not be sent. Ask the reporter to verify their email before signing in.'
        : 'Reporter created. A confirmation link was sent to their campus email.' }, 201);
    }
    return json({ ok: true }, 201);
  } catch (error) {
    console.error('Manage accounts failed', error instanceof Error ? error.name : 'database error');
    return fail('The account service could not complete this request. Try again.', 500);
  }
});

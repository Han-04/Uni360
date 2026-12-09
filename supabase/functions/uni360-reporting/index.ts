import { createClient } from 'npm:@supabase/supabase-js@2.119.0';
import { validatePhoto } from '../corrective-intake/photo.ts';
import { validateVideo } from '../corrective-intake/video.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
};
const reply = (body: object, status = 200) => Response.json(body, { status, headers: cors });
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const maxBytes = 10 * 1024 * 1024;
const mime: Record<string, string> = {
  jpg: 'image/jpeg', png: 'image/png', webp: 'image/webp',
  mp4: 'video/mp4', mov: 'video/quicktime', webm: 'audio/webm', m4a: 'audio/mp4',
};

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  if (request.method === 'GET') {
    const agent = request.headers.get('user-agent') ?? '';
    const ios = /iPad|iPhone|iPod/.test(agent) || /Macintosh.*Mobile/.test(agent);
    const store = ios
      ? Deno.env.get('UNI360_APP_STORE_URL') ?? 'https://apps.apple.com/'
      : Deno.env.get('UNI360_PLAY_STORE_URL') ?? 'https://play.google.com/store/search?q=Uni360&c=apps';
    return Response.redirect(store, 302);
  }
  if (request.method !== 'POST') return reply({ error: 'Method not allowed.' }, 405);
  if (Number(request.headers.get('content-length')) > 14 * 1024 * 1024) {
    return reply({ error: 'Choose an attachment of 10 MB or smaller.' }, 413);
  }
  const input = await request.json().catch(() => null);
  const { id, ticket, slot, extension, data } = input ?? {};
  if (typeof id !== 'string' || !uuid.test(id) || typeof ticket !== 'string' || !uuid.test(ticket)
      || !Number.isInteger(slot) || slot < 0 || slot > 7
      || typeof extension !== 'string' || !Object.hasOwn(mime, extension)
      || (slot === 7) !== ['webm', 'm4a'].includes(extension)
      || typeof data !== 'string' || data.length > Math.ceil(maxBytes / 3) * 4) {
    return reply({ error: 'Invalid report attachment.' }, 400);
  }
  const client = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: allowed, error: checkError } = await client.rpc('corrective_guest_upload_allowed', {
    report_id: id, ticket,
  });
  if (checkError || allowed !== true) return reply({ error: 'The upload session expired.' }, 403);
  try {
    const bytes = Uint8Array.from(atob(data), (value) => value.charCodeAt(0));
    if (bytes.length === 0 || bytes.length > maxBytes) return reply({ error: 'Invalid attachment size.' }, 400);
    const invalid = slot === 7
      ? (extension === 'webm'
        ? bytes[0] !== 0x1a || bytes[1] !== 0x45 || bytes[2] !== 0xdf || bytes[3] !== 0xa3
        : String.fromCharCode(...bytes.slice(4, 8)) !== 'ftyp') && 'Invalid audio recording.'
      : ['mp4', 'mov'].includes(extension)
        ? validateVideo(bytes)
        : validatePhoto(bytes, extension);
    if (invalid) return reply({ error: invalid }, 400);
    const path = `guest/${id}/${ticket}/${slot}.${extension}`;
    const { error } = await client.storage.from('corrective-evidence').upload(path, bytes, {
      contentType: mime[extension], upsert: true,
    });
    if (error) return reply({ error: 'The attachment could not be saved. Try again.' }, 503);
    return reply({ path });
  } catch {
    return reply({ error: 'Could not read the attachment.' }, 400);
  }
});

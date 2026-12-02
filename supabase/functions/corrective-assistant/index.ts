import { createClient } from 'npm:@supabase/supabase-js@2.119.0';
import { classifyQuestion, parseQuestion } from './assistant.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const json = (body: object, status = 200) => Response.json(body, { status, headers: cors });

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  if (request.method !== 'POST') return json({ error: 'Method not allowed.' }, 405);
  const token = request.headers.get('Authorization')?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return json({ error: 'Sign in to use the assistant.' }, 401);
  if (Number(request.headers.get('Content-Length')) > 4096) {
    return json({ error: 'The question is too long.' }, 413);
  }
  const input = parseQuestion(await request.json().catch(() => null));
  if (!input) return json({ error: 'Enter a short question about Uni360.' }, 400);

  try {
    const client = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: `Bearer ${token}` } },
    });
    const { data: identity } = await client.auth.getUser(token);
    const user = identity.user;
    if (!user) return json({ error: 'Sign in to use the assistant.' }, 401);
    const { data: account, error } = await client.from('account').select('is_active')
      .eq('user_id', user.id).maybeSingle();
    if (error || account?.is_active !== true) return json({ error: 'An active account is required.' }, 403);
    const intent = await classifyQuestion(input, { apiKey: Deno.env.get('Uni360_OPENROUTER') });
    return json({ intent });
  } catch {
    return json({ intent: null });
  }
});

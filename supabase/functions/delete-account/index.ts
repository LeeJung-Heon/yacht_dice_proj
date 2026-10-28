// 앱 안 계정 삭제. 사용자 JWT와 Apple 재로그인의 인증 코드를 받아 Apple 토큰을 철회하고, 좌석을 대리 계정으로 바꾼 뒤 사용자를 지운다.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { clientSecret, exchangeCode, revoke } from "./apple.ts";
import { handleDelete } from "./handler.ts";

function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`${name} 시크릿이 없다`);
  return value;
}

Deno.serve(async (req: Request) => {
  const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
  const clientId = env("APPLE_CLIENT_ID");
  const secret = () => clientSecret(env("APPLE_TEAM_ID"), clientId, env("APPLE_SIWA_KEY_ID"),
    env("APPLE_SIWA_PRIVATE_KEY").replace(/\\n/g, "\n"));
  return await handleDelete(req, {
    getUser: async (jwt) => {
      const { data, error } = await admin.auth.getUser(jwt);
      return error || !data.user ? null : { id: data.user.id, isAnonymous: data.user.is_anonymous ?? false };
    },
    exchangeCode: async (code) => exchangeCode(fetch, clientId, await secret(), code),
    revoke: async (token) => revoke(fetch, clientId, await secret(), token),
    ghostUid: async () => {
      const read = async () => (await admin.from("app_config").select("value").eq("key", "deleted_user_uid").maybeSingle()).data?.value as string | undefined;
      const existing = await read();
      if (existing) return existing;
      const { data, error } = await admin.auth.admin.createUser({
        email: `deleted-user-${crypto.randomUUID()}@invalid.yacht`, email_confirm: true, user_metadata: { ghost: true },
      });
      if (error || !data.user) throw new Error(`대리 계정을 만들지 못했다: ${error?.message}`);
      await admin.from("app_config").upsert({ key: "deleted_user_uid", value: data.user.id }, { onConflict: "key", ignoreDuplicates: true });
      return (await read()) ?? data.user.id;
    },
    prepare: async (uid, ghost) => {
      const { error } = await admin.rpc("prepare_account_deletion", { p_uid: uid, p_ghost: ghost });
      if (error) throw new Error(error.message);
    },
    deleteUser: async (uid) => {
      const { error } = await admin.auth.admin.deleteUser(uid);
      if (error) throw new Error(error.message);
    },
  });
});

// Supabase Edge Function: geo  (JWT 검증 끔)
// 휴대폰 자동화(아이폰 단축어 등)가 스터디 장소에 도착/출발할 때 이 주소를 부릅니다.
//   https://kuemkfbraiamndtupxgg.supabase.co/functions/v1/geo?k=in&t=개인토큰   (출발은 k=out)
// 위치 좌표는 받지 않습니다. 토큰 주인에게 '입실/퇴실할까요?' 확인 알림만 보내고, 기록은 하지 않습니다.
import { createClient } from "npm:@supabase/supabase-js@2";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const MSG: Record<string, string> = {
  sent: "확인 알림을 보냈어요. 알림에서 버튼을 눌러야 기록됩니다.",
  already_in: "이미 입실 중이라 알림을 보내지 않았어요.",
  away_now: "이미 외출 중으로 기록돼 있어 알림을 보내지 않았어요.",
  not_in: "오늘 입실 기록이 없어 퇴실 알림을 보내지 않았어요.",
  off_day: "오늘은 결석·휴무로 표시돼 있어 알림을 보내지 않았어요.",
  unknown: "주소가 맞지 않아요. 앱에서 자동화 주소를 다시 만들어 주세요.",
  bad: "잘못된 요청이에요.",
};

Deno.serve(async (req) => {
  const u = new URL(req.url);
  let k = u.searchParams.get("k"), t = u.searchParams.get("t");
  if ((!k || !t) && req.method === "POST") {
    try { const b = await req.json(); k = k || b.k; t = t || b.t; } catch (_) { /* 빈 본문 */ }
  }
  const { data, error } = await sb.rpc("study_geo_ping", { p_token: t ?? "", p_kind: k ?? "" });
  if (error) { console.error(error); return new Response("서버 오류", { status: 500 }); }
  const r = String(data);
  return new Response(MSG[r] ?? r, {
    status: r === "unknown" ? 404 : r === "bad" ? 400 : 200,
    headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store" },
  });
});

"""Single-use, read-only personal statement. GET has no side effects or private data."""

import base64
import hashlib
import hmac
import json
import re
import time
from dataclasses import dataclass, field

from sqlalchemy import text

from telegram_expenses import (
    _access,
    _chat_grant,
    _mac,
    _capability,
    valid_capability,
    current_view,
)

ORIGIN = "https://waicgx6cdisw2ahaxka4yb2kfu0tlxau.lambda-url.ap-southeast-2.on.aws"
PATH = "/v1/telegram/sheet"
TTL = 300


@dataclass(repr=False)
class Invitation:
    address: str
    code: str = field(repr=False)
    token: str = field(repr=False)

    def send(self):
        from firebase_authz.oracle_email import send_email

        send_email(
            self.address,
            "Your private ledger sheet code",
            f"Your read-only sheet code is {self.code}. Enter it only on the InsightFlow sheet you requested. "
            "It expires in five minutes. Do not send it in Telegram. Ignore this email if you did not request it.",
        )
        return (
            "Read-only sheet · opens once within 5 minutes. Use the separate code sent by email. "
            "Keep expenses unlocked until you open it. Never forward this link.\n"
            + ORIGIN
            + PATH
            + "#"
            + self.token
        )


def _key(token):
    return "tg:sheet:" + hashlib.sha256(token.encode()).hexdigest()


def _proof(row, view, nonce, code):
    return _mac(
        "sheet-code-v1", row.binding, row.sent_at, nonce, code, view.data()
    ).hex()


def issue(db, row, now, view):
    from personal_expenses import _expense_code

    # Reuse the owner's email budget without changing the current chat session ID.
    last = db.scalar(
        text(
            "SELECT max(window_start) FROM api_rate_limit_buckets WHERE bucket_key LIKE 'tg:sheet:%'"
        )
    )
    if last and last + 60 > now:
        return f"Wait {last + 60 - now} seconds for another sheet."
    restart = row.window_start <= now - 3600
    if not restart and row.sends >= 5:
        return "Email code limit reached. Try again after the hourly window resets."
    code = _expense_code(variable_digits=True)
    nonce = _capability("sheet")
    token = nonce + "." + _proof(row, view, nonce, code)
    db.execute(
        text("DELETE FROM api_rate_limit_buckets WHERE bucket_key LIKE 'tg:sheet:%'")
    )
    db.execute(
        text("""INSERT INTO api_rate_limit_buckets(bucket_key,window_start,request_count)
                       VALUES(:key,:now,0)"""),
        {"key": _key(token), "now": now},
    )
    db.execute(
        text("""UPDATE personal_finance.telegram_access SET window_start=:start,sends=:count
                       WHERE singleton"""),
        {
            "start": now if restart else row.window_start,
            "count": 1 if restart else row.sends + 1,
        },
    )
    return Invitation(row.email, code, token)


def _redeem(engine, data):
    if not isinstance(data, dict):
        return None
    token, code = data.get("token"), data.get("code")
    if (
        not isinstance(token, str)
        or not isinstance(code, str)
        or not re.fullmatch("[0-9]{6,10}", code)
    ):
        return None
    nonce, _, proof = token.rpartition(".")
    if not valid_capability("sheet", nonce) or not re.fullmatch("[0-9a-f]{64}", proof):
        return None
    with engine.begin() as db:
        row = _access(db)
        now = int(time.time())
        if not row or not _chat_grant(row) or row.grant_expires <= now:
            return None
        key = _key(token)
        issued = db.scalar(
            text("""UPDATE api_rate_limit_buckets SET request_count=request_count+1
              WHERE bucket_key=:key AND request_count<5 AND window_start>:cutoff
              RETURNING window_start"""),
            {"key": key, "cutoff": now - TTL},
        )
        if issued is None:
            return None
        view = current_view(db, row)
        if not view or not hmac.compare_digest(proof, _proof(row, view, nonce, code)):
            return None
        db.execute(
            text(
                "UPDATE api_rate_limit_buckets SET request_count=5 WHERE bucket_key=:key"
            ),
            {"key": key},
        )
        seconds = min(issued + TTL, row.grant_expires) - int(time.time())
        if seconds <= 0:
            return None
        return {**view.data(), "seconds": seconds}


_PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>InsightFlow | Private ledger</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#eef4f6;color:#142c3c;font:16px/1.45 system-ui,sans-serif}
main{width:min(960px,95%);margin:5vh auto;padding:clamp(16px,4vw,36px);border-radius:18px;background:white}
small{color:#09685d;letter-spacing:.12em;font-weight:bold}h1{margin:.3em 0;font-size:clamp(24px,6vw,36px)}
form{max-width:380px;margin-top:24px} input,button{color:inherit;font:inherit;padding:12px;border:1px solid #698391;border-radius:8px;width:100%;margin:8px 0}
button{background:#086960;color:white;border:none;cursor:pointer;font-weight:bold}button:disabled{opacity:.55}
p{color:#475f6c}section{overflow:auto}table{border-collapse:collapse;width:100%;font-size:15px;font-variant-numeric:tabular-nums}
td,th{padding:12px 9px;text-align:left;border-bottom:1px solid #e0eaed;white-space:nowrap}
th{background:#102d40;color:white}td:nth-child(2){white-space:normal;min-width:130px;overflow-wrap:anywhere}
td:nth-last-child(-n+3),th:nth-last-child(-n+3){text-align:right}tr:nth-child(even){background:#f4f8fa}
tr.day-end{background:#dfece9;font-weight:bold;color:#08574e}
tr.day-end td:first-child{text-align:left}td.debit{color:#a13724}td.credit{color:#086960}
dl{display:grid;grid-template-columns:1fr auto;gap:7px 12px;margin:24px 0}dd{font-weight:bold;margin:0;text-align:right}
#close{width:auto;padding-inline:24px}
dl>dt:nth-of-type(5),dl>dd:nth-of-type(5){color:#086960;border-top:2px solid #dfece9;padding-top:8px;font-weight:bold}
@media(max-width:740px){
  main{margin:2vh auto}section{border-radius:8px}dl{font-size:15px}
  table,tbody{display:block}
  thead{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}
  tbody tr{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:4px 8px;padding:12px 10px;border-top:1px solid #dce7eb}
  td,td:nth-child(2){border:0;padding:0;min-width:0;white-space:normal;overflow-wrap:anywhere}
  td:nth-child(2){grid-row:1;grid-column:1;font-weight:bold}
  td:nth-child(4),td:nth-child(5){grid-row:1;grid-column:2;font-weight:bold}
  td:nth-child(4):empty,td:nth-child(5):empty{display:none}
  td:nth-child(4)::before{content:"Debit "}td:nth-child(5)::before{content:"Credit "}
  td:nth-child(1),td:nth-child(3),td:nth-child(6){font-size:13px;color:#475f6c}
  td:nth-child(3){grid-row:2;grid-column:1}
  td:nth-child(1){grid-row:3;grid-column:1}
  td:nth-child(6){grid-column:2;grid-row:2/4;align-self:end}
  td:nth-child(6)::before{content:"Balance";display:block}
  tr.day-end td:first-child,tr.day-end td:last-child{grid-row:1;color:#08574e;min-width:0;font-size:14px}
  tr.day-end td:last-child{grid-column:2;text-align:right}
}
</style></head><body><main><small>INSIGHTFLOW &nbsp; / &nbsp; PRIVATE</small><h1 id="ledger">Private ledger</h1>
<p id="status" role="status">Enter the separate code sent to your email. This read-only link works once.</p>
<form><label for="otp">Sheet code</label><input required id="otp" type="password" autocomplete="one-time-code" inputmode="numeric" pattern="[0-9]{6,10}" maxlength="10">
<button>Open ledger</button></form><div hidden id="view"><dl></dl>
<section aria-label="Ledger entries" tabindex="0"><table><thead><tr><th>Date</th><th>Description</th><th>Type</th><th>Debit</th><th>Credit</th><th>Balance</th></tr></thead><tbody></tbody></table></section>
<p>Amounts in INR. Spending reduces the net balance. Based on your entries only.</p><button id="close">Close ledger</button></div></main>
<script nonce="NONCE">
(()=>{
let token=location.hash.slice(1), timer, ended=false, busy=false;
history.replaceState(null,"",location.pathname);
const get=s=>document.querySelector(s), form=get("form"), info=get("#status"), view=get("#view");
function end(){
  ended=true;token="";clearInterval(timer);form.reset();form.hidden=true;view.replaceChildren();view.hidden=true;
  info.textContent="Sheet closed. Request a new /sheet in your private chat.";
}
if(!token){end();return;}
const cell=(parent,tag,val)=>{const node=document.createElement(tag);node.textContent=val;parent.append(node);return node;};
get("#close").onclick=end;
addEventListener("offline",end);addEventListener("pagehide",end);
document.addEventListener("visibilitychange",()=>{if(document.hidden && (busy || !view.hidden)) end();});
form.onsubmit=async e=>{
  e.preventDefault(); if(ended||busy)return;
  busy=true;get("button").disabled=true;
  const start=Date.now();
  try{
    const response=await fetch(location.pathname,{method:"POST",headers:{"Content-Type":"application/json"},
        body:JSON.stringify({token,code:get("#otp").value}),cache:"no-store",credentials:"omit",redirect:"error"});
    form.reset();
    if(ended)return;
    if(!response.ok){info.textContent="Code or link unavailable. Check the email code, or request a new /sheet.";return;}
    const data=await response.json();
    document.getElementById("ledger").textContent=data.ledger+" ledger";
    if(ended||document.hidden)return end();
    token="";form.hidden=true;
    for(const [k,v] of data.summary){cell(get("dl"),"dt",k);cell(get("dl"),"dd",v);}
    data.rows.forEach((row,i)=>{
      const tr=cell(get("tbody"),"tr","");
      row.forEach((value,j)=>{
        const td=cell(tr,"td",value);
        if(j===3 || j===4)td.className=j===3?"debit":"credit";
      });
      if(data.day_ends.includes(i)){
        const close=cell(get("tbody"),"tr","");
        close.className="day-end";
        cell(close,"td",row[0]+" · Day-end balance").colSpan=5;
        cell(close,"td",row[5]);
      }
    });
    view.hidden=false;
    const tick=()=>{
      const left=Math.floor((start+data.seconds*1000-Date.now())/1000);
      if(left<=0)return end();
      info.textContent=data.source+" · Read only · Closes in "+Math.floor(left/60)+"m "+String(left%60).padStart(2,"0")+"s";
    };
    timer=setInterval(tick,500);tick();
  }catch{end();}finally{busy=false;get("button").disabled=false;}
};
})();
</script></body></html>"""


def handle(event, engine):
    import secrets

    nonce = secrets.token_urlsafe(20)
    headers = {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "private, no-store",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "same-origin",
        "X-Frame-Options": "DENY",
        "X-Robots-Tag": "noindex, nofollow",
        "Content-Security-Policy": f"default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-{nonce}'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
    }
    method = event.get("requestContext", {}).get("http", {}).get("method")
    denied = {"statusCode": 403, "headers": headers, "body": "{}"}
    if event.get("rawPath") != PATH or event.get("rawQueryString"):
        return denied
    if method == "GET":
        headers["Content-Type"] = "text/html; charset=utf-8"
        return {
            "statusCode": 200,
            "headers": headers,
            "body": _PAGE.replace("NONCE", nonce),
        }
    incoming = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    body = event.get("body")
    if (
        method != "POST"
        or incoming.get("origin") != ORIGIN
        or incoming.get("content-type", "").split(";")[0] != "application/json"
        or not isinstance(body, str)
        or len(body) > 1024
    ):
        return denied
    try:
        if event.get("isBase64Encoded"):
            body = base64.b64decode(body, validate=True).decode()
        data = _redeem(engine, json.loads(body))
        if data:
            return {"statusCode": 200, "headers": headers, "body": json.dumps(data)}
    except Exception:
        # Never include a request body, URL, code or financial data in error logs.
        return denied
    return denied

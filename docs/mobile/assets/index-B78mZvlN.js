(function(){const t=document.createElement("link").relList;if(t&&t.supports&&t.supports("modulepreload"))return;for(const i of document.querySelectorAll('link[rel="modulepreload"]'))s(i);new MutationObserver(i=>{for(const c of i)if(c.type==="childList")for(const o of c.addedNodes)o.tagName==="LINK"&&o.rel==="modulepreload"&&s(o)}).observe(document,{childList:!0,subtree:!0});function n(i){const c={};return i.integrity&&(c.integrity=i.integrity),i.referrerPolicy&&(c.referrerPolicy=i.referrerPolicy),i.crossOrigin==="use-credentials"?c.credentials="include":i.crossOrigin==="anonymous"?c.credentials="omit":c.credentials="same-origin",c}function s(i){if(i.ep)return;i.ep=!0;const c=n(i);fetch(i.href,c)}})();const Ue="muse_mobile_relay_conn_v1";function ot(e){const t=e.length%4===0?"":"=".repeat(4-e.length%4),n=(e+t).replace(/-/g,"+").replace(/_/g,"/"),s=atob(n),i=new Uint8Array(s.length);for(let c=0;c<s.length;c++)i[c]=s.charCodeAt(c);return i}function Oe(e){let t="";for(let n=0;n<e.length;n++)t+=String.fromCharCode(e[n]);return btoa(t)}function Ne(e){const t=atob(e),n=new Uint8Array(t.length);for(let s=0;s<t.length;s++)n[s]=t.charCodeAt(s);return n}function Ye(e,t){const n=(e||"").trim();if(!n)return null;let s="",i=t||"";if(n.includes("#")){const u=n.indexOf("#"),g=n.slice(0,u);if(s=n.slice(u+1),/^https?:\/\//i.test(g))try{i=new URL(g).origin}catch{}}else if(n.includes("?")){const u=n.indexOf("?"),g=n.slice(0,u);if(s=n.slice(u+1),/^https?:\/\//i.test(g))try{i=new URL(g).origin}catch{}}else if(n.includes("="))s=n;else return null;const c=new URLSearchParams(s),o=(c.get("relay")||"").trim(),p=(c.get("room")||"").trim(),f=(c.get("key")||"").trim();if(o&&p&&f&&/^(?:https?|wss?):\/\//i.test(o))return{mode:"relay",relayUrl:o.replace(/\/+$/,""),roomId:p,e2eeKey:f};const a=(c.get("pair")||c.get("token")||"").trim(),d=(c.get("host")||i||"").trim().replace(/\/+$/,"");return a&&d&&/^https?:\/\//i.test(d)?{mode:"lan",hostUrl:d,token:a}:null}function rt(){try{const e=localStorage.getItem(Ue);if(!e)return null;const t=JSON.parse(e);if(t&&t.mode==="lan"&&t.hostUrl&&t.token||t&&t.mode==="relay"&&t.relayUrl&&t.roomId&&t.e2eeKey)return t}catch{}return null}function lt(e){return e.mode==="relay"?`#relay=${encodeURIComponent(e.relayUrl)}&room=${encodeURIComponent(e.roomId)}&key=${encodeURIComponent(e.e2eeKey)}`:typeof window<"u"&&window.location.origin===e.hostUrl?`#pair=${encodeURIComponent(e.token)}`:`#host=${encodeURIComponent(e.hostUrl)}&pair=${encodeURIComponent(e.token)}`}function ct(e){return`${typeof window<"u"?`${window.location.origin}${window.location.pathname}`:"https://fallahibagaskara.github.io/muse-switcher/mobile/"}${lt(e)}`}function Ke(e){try{window.location.hash&&window.history.replaceState(null,"",`${window.location.pathname}${window.location.search}`)}catch{}}function Ve(e){try{localStorage.setItem(Ue,JSON.stringify(e))}catch{}Ke()}function dt(){try{localStorage.removeItem(Ue)}catch{}try{window.history.replaceState(null,"",window.location.pathname+window.location.search)}catch{}}function ut(){const e=window.location.hash||"";if(!e||e.length<4)return null;const t=Ye(window.location.href,window.location.origin);return t&&Ve(t),t}class pt{constructor(t,n){this.ws=null,this.cryptoKey=null,this.pending=new Map,this.reconnectTimer=null,this.pingTimer=null,this.lastRxAt=0,this.onWakeBound=null,this.destroyed=!1,this.status={connected:!1,hostOnline:!1,latencyMs:null,error:null},this.cfg=t,this.onStatusChange=n}get config(){return this.cfg}emitStatus(t){this.status={...this.status,...t},this.onStatusChange(this.status)}async connect(){if(this.cfg.mode==="lan"){this.emitStatus({connected:!0,hostOnline:!0,error:null});return}if(!this.cryptoKey){let t;try{t=ot(this.cfg.e2eeKey)}catch{this.emitStatus({connected:!1,hostOnline:!1,error:"Invalid pairing key format; please scan the pairing code again"});return}if(t.length!==32){this.emitStatus({connected:!1,hostOnline:!1,error:"Invalid pairing key format (must be 32 bytes)"});return}const n=t.buffer.slice(t.byteOffset,t.byteOffset+t.byteLength);this.cryptoKey=await crypto.subtle.importKey("raw",n,"AES-GCM",!1,["encrypt","decrypt"])}this.attachWakeListeners(),this.openWebSocket()}attachWakeListeners(){this.onWakeBound||typeof window>"u"||(this.onWakeBound=()=>{if(this.destroyed||this.cfg.mode!=="relay"||typeof document<"u"&&document.visibilityState==="hidden")return;const t=this.lastRxAt>0&&Date.now()-this.lastRxAt>2e4;if(!this.ws||this.ws.readyState!==WebSocket.OPEN||t)this.forceReconnect();else try{this.ws.send(JSON.stringify({type:"ping",ts:Date.now()}))}catch{this.forceReconnect()}},window.addEventListener("online",this.onWakeBound),window.addEventListener("focus",this.onWakeBound),typeof document<"u"&&document.addEventListener("visibilitychange",this.onWakeBound))}forceReconnect(){if(this.destroyed||this.cfg.mode!=="relay")return;this.reconnectTimer&&(window.clearTimeout(this.reconnectTimer),this.reconnectTimer=null),this.pingTimer&&(window.clearInterval(this.pingTimer),this.pingTimer=null);const t=this.ws;if(this.ws=null,t){t.onclose=null,t.onerror=null,t.onmessage=null;try{t.close()}catch{}}this.openWebSocket()}openWebSocket(){if(this.destroyed||this.cfg.mode!=="relay"||this.ws&&(this.ws.readyState===WebSocket.OPEN||this.ws.readyState===WebSocket.CONNECTING))return;const n=`${this.cfg.relayUrl.replace(/^http:\/\//i,"ws://").replace(/^https:\/\//i,"wss://")}/ws?room=${encodeURIComponent(this.cfg.roomId)}&role=client`;try{const s=new WebSocket(n);this.ws=s,this.lastRxAt=Date.now(),s.onopen=()=>{this.ws===s&&(this.lastRxAt=Date.now(),this.emitStatus({connected:!0,error:null}),this.pingTimer&&window.clearInterval(this.pingTimer),this.pingTimer=window.setInterval(()=>{if(!(this.ws!==s||s.readyState!==WebSocket.OPEN)){if(Date.now()-this.lastRxAt>34e3){this.forceReconnect();return}try{s.send(JSON.stringify({type:"ping",ts:Date.now()}))}catch{this.forceReconnect()}}},15e3))},s.onmessage=i=>{this.ws===s&&(this.lastRxAt=Date.now(),this.handleWsMessage(String(i.data||"")))},s.onerror=()=>{this.ws===s&&this.emitStatus({error:"Relay connection error — retrying…"})},s.onclose=()=>{this.ws===s&&(this.ws=null,this.emitStatus({connected:!1,hostOnline:!1}),this.pingTimer&&(window.clearInterval(this.pingTimer),this.pingTimer=null),this.destroyed||(this.reconnectTimer&&window.clearTimeout(this.reconnectTimer),this.reconnectTimer=window.setTimeout(()=>this.openWebSocket(),2200)))}}catch(s){this.emitStatus({connected:!1,hostOnline:!1,error:s instanceof Error?s.message:"Could not establish a WebSocket connection"})}}async handleWsMessage(t){let n;try{n=JSON.parse(t)}catch{return}if(n.type==="presence"||n.type==="pong"){this.emitStatus({connected:!0,hostOnline:!!n.hostOnline,error:n.hostOnline?null:"Muse Switcher on the desktop is offline"});return}if(n.type==="error"){const s=typeof n.id=="string"?n.id:"",i=n.message==="host_offline"?"Muse Switcher on the desktop is offline — make sure the app is open on the computer and Phone Link is on":String(n.message||"Relay returned an error");if(s&&this.pending.has(s)){const c=this.pending.get(s);window.clearTimeout(c.timer),this.pending.delete(s),c.reject(new Error(i))}else this.emitStatus({hostOnline:n.message!=="host_offline",error:i});return}if(n.type==="e2ee"&&typeof n.iv=="string"&&typeof n.ct=="string"&&this.cryptoKey)try{const s=Ne(n.iv),i=Ne(n.ct),c=s.buffer.slice(s.byteOffset,s.byteOffset+s.byteLength),o=i.buffer.slice(i.byteOffset,i.byteOffset+i.byteLength),p=await crypto.subtle.decrypt({name:"AES-GCM",iv:c},this.cryptoKey,o),f=new TextDecoder().decode(p),a=JSON.parse(f);if(a.dir&&a.dir!=="h2c"||a.roomId&&this.cfg.mode==="relay"&&a.roomId!==this.cfg.roomId)return;if(a.id&&this.pending.has(a.id)){const d=this.pending.get(a.id);window.clearTimeout(d.timer),this.pending.delete(a.id),a.ok?d.resolve(a.data):d.reject(new Error(a.error||"Desktop execution failed"))}}catch{}}async rpc(t,n={},s=25e3){const i=performance.now();if(this.cfg.mode==="lan"){const d=new AbortController,u=window.setTimeout(()=>d.abort(),s);try{const g=await fetch(`${this.cfg.hostUrl}/api/rpc`,{method:"POST",headers:{"Content-Type":"application/json",Authorization:`Bearer ${this.cfg.token}`},body:JSON.stringify({method:t,params:n}),signal:d.signal});if(window.clearTimeout(u),g.status===401)throw new Error("Pairing token expired — scan the QR code on the desktop to pair again");const k=await g.json(),L=Math.round(performance.now()-i);if(!k.ok)throw new Error(k.error||`Request failed (${g.status})`);return this.emitStatus({connected:!0,hostOnline:!0,latencyMs:L,error:null}),k.data}catch(g){window.clearTimeout(u);const k=g instanceof Error&&g.name==="AbortError"?"Request timed out — check that your phone and computer are on the same network":g instanceof Error?g.message:"Failed to connect to the computer";throw this.emitStatus({connected:!1,hostOnline:!1,error:k}),new Error(k)}}if(this.cryptoKey||await this.connect(),!this.ws||this.ws.readyState!==WebSocket.OPEN)throw this.openWebSocket(),new Error("Connecting to the public encrypted relay — please retry in a moment…");const c=`m_${Date.now().toString(36)}_${Math.random().toString(36).slice(2,8)}`,o=new TextEncoder().encode(JSON.stringify({id:c,method:t,params:n,ts:Date.now(),dir:"c2h",roomId:this.cfg.roomId})),p=crypto.getRandomValues(new Uint8Array(12)),f=await crypto.subtle.encrypt({name:"AES-GCM",iv:p},this.cryptoKey,o),a={v:1,type:"e2ee",id:c,iv:Oe(p),ct:Oe(new Uint8Array(f))};return new Promise((d,u)=>{const g=window.setTimeout(()=>{this.pending.delete(c),u(new Error("Remote response timed out — check that the desktop is online"))},s);this.pending.set(c,{resolve:k=>{this.emitStatus({connected:!0,hostOnline:!0,latencyMs:Math.round(performance.now()-i),error:null}),d(k)},reject:u,timer:g}),this.ws.send(JSON.stringify(a))})}destroy(){this.destroyed=!0,this.onWakeBound&&typeof window<"u"&&(window.removeEventListener("online",this.onWakeBound),window.removeEventListener("focus",this.onWakeBound),typeof document<"u"&&document.removeEventListener("visibilitychange",this.onWakeBound),this.onWakeBound=null),this.reconnectTimer&&window.clearTimeout(this.reconnectTimer),this.pingTimer&&window.clearInterval(this.pingTimer);for(const t of this.pending.values())window.clearTimeout(t.timer),t.reject(new Error("Connection closed"));this.pending.clear();try{this.ws?.close()}catch{}this.ws=null}}const Je="muse_mobile_last_account_v1",Xe="https://github.com/fallahibagaskara/muse-switcher",ht='<svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .5C5.65.5.5 5.65.5 12c0 5.08 3.29 9.39 7.86 10.91.57.1.78-.25.78-.55v-1.94c-3.2.7-3.87-1.54-3.87-1.54-.52-1.33-1.28-1.68-1.28-1.68-1.04-.71.08-.7.08-.7 1.15.08 1.76 1.18 1.76 1.18 1.03 1.76 2.69 1.25 3.35.96.1-.74.4-1.25.73-1.54-2.55-.29-5.23-1.28-5.23-5.68 0-1.25.45-2.28 1.18-3.08-.12-.29-.51-1.46.11-3.04 0 0 .97-.31 3.17 1.18a10.9 10.9 0 0 1 5.76 0c2.2-1.49 3.17-1.18 3.17-1.18.62 1.58.23 2.75.11 3.04.74.8 1.18 1.83 1.18 3.08 0 4.41-2.69 5.39-5.25 5.67.41.36.78 1.06.78 2.13v3.16c0 .31.21.66.79.55A11.5 11.5 0 0 0 23.5 12C23.5 5.65 18.35.5 12 .5Z"/></svg>';let h=null,C={connected:!1,hostOnline:!1,latencyMs:null,error:null},x=null,v="account_chat",r=null,_=null,M=!1,A=!1,Ae=!1,j=!1,Q=!1,H=new Map,fe=new Map,Be=new Map,be=new Map,se=null,ce=!1,re=!1,te=0,ie=null,B=null,de="native",F=!1,le=0,ne=0,ke="";function $e(){le+=1,ne+=1,B=null,j=!1,F=!1}let je=new Map,ye=new Map,pe=new Map,K=!1,Se=null,Ie=null,Me=null,U="",he="",X="",N=[],V=null;function l(e){return String(e??"").replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;").replace(/'/g,"&#39;")}function Ee(e){const t=String(e||"").trim();return/^data:image\/(?:png|jpeg|jpg|webp|gif);base64,[A-Za-z0-9+/=]+$/i.test(t)?t:""}function _e(e){const t=String(e||"").trim();return/^https?:\/\/[^\s"'<>]+$/i.test(t)?t:Ee(t)}function Pe(e){const t=String(e||"").trim();return!t||/[<>;{}()\\]|url\s*\(|expression\s*\(/i.test(t)?"":t.slice(0,64)}function De(e,t){const n=String(e||"").replace(/\[\[hatch_widget:[^\]]+\]\]/gi,"");try{const i=new DOMParser().parseFromString(n,"text/html");return i.querySelectorAll("script, iframe, object, embed, applet, frame, frameset, meta[http-equiv], base").forEach(c=>c.remove()),i.querySelectorAll("*").forEach(c=>{for(const o of Array.from(c.attributes)){const p=o.name.toLowerCase(),f=o.value.trim();(p.startsWith("on")||p==="srcdoc"||(p==="href"||p==="src"||p==="action"||p==="formaction"||p==="xlink:href")&&/^(?:javascript|vbscript|data:text\/html):/i.test(f.replace(/[\s\u0000-\u001f]+/g,"")))&&c.removeAttribute(o.name)}}),t?`<!doctype html>
${i.documentElement.outerHTML}`:i.body.innerHTML}catch{return l(n)}}function mt(){const e=new Uint8Array(12);return typeof crypto<"u"&&crypto.getRandomValues&&crypto.getRandomValues(e),Array.from(e,t=>t.toString(16).padStart(2,"0")).join("")||String(Date.now())}function Qe(e){const t=String(e||"").replace(/\[\[hatch_widget:[^\]]+\]\]/gi,"").trim(),n=[],s=c=>{const o=n.length;return n.push(c),`\0HOLD${o}\0`};let i=l(t);return i=i.replace(/```([\s\S]*?)```/g,(c,o)=>s(`<pre><code>${o.trim()}</code></pre>`)),i=i.replace(/`([^`\n]+)`/g,(c,o)=>s(`<code>${o}</code>`)),i=i.replace(/\[([^\]]{1,120})\]\((https?:\/\/[^\s<>"')]+)\)/g,(c,o,p)=>s(`<a href="${p}" target="_blank" rel="noopener noreferrer">${o}</a>`)),i=i.replace(/\*\*([^*\n]+)\*\*/g,"<strong>$1</strong>"),i=i.replace(/(https?:\/\/[^\s<>"')]+)/g,'<a href="$1" target="_blank" rel="noopener noreferrer">$1</a>'),i.replace(/\u0000HOLD(\d+)\u0000/g,(c,o)=>n[Number(o)]??"")}function Ze(e,t){if(!e)return"";const n=String(t||"").trim().slice(0,220);return`<div class="approval-banner">
    <div class="approval-info">
      <div class="approval-title">⚠️ 该账号有待确认的工具授权</div>
      ${n?`<div class="approval-detail">${l(n)}</div>`:""}
    </div>
    <div class="approval-actions">
      <button class="btn sm" id="btn-deny-pending">拒绝</button>
      <button class="btn sm primary" id="btn-approve-pending">允许</button>
    </div>
  </div>`}async function gt(e){return new Promise(t=>{const n=new FileReader;n.onerror=()=>t(null),n.onload=()=>{const s=new Image;s.onerror=()=>t(null),s.onload=()=>{try{const c=Math.min(1,1200/Math.max(s.width||1,s.height||1)),o=Math.max(1,Math.round((s.width||1)*c)),p=Math.max(1,Math.round((s.height||1)*c)),f=document.createElement("canvas");f.width=o,f.height=p;const a=f.getContext("2d");if(!a){t(null);return}a.drawImage(s,0,0,o,p);const d=f.toDataURL("image/jpeg",.8);if(!d||!d.startsWith("data:image/")){t(null);return}t({id:`mob_${Date.now().toString(36)}_${Math.random().toString(36).slice(2,7)}`,name:(e.name||"photo.jpg").replace(/\.[^.]+$/,"")+".jpg",mimeType:"image/jpeg",dataUrl:d})}catch{t(null)}},s.src=String(n.result||"")},n.readAsDataURL(e)})}function b(e,t=2200){Se=e,We(),Ie&&window.clearTimeout(Ie),Ie=window.setTimeout(()=>{Se=null,We()},t)}function We(){let e=document.getElementById("muse-mobile-toast");if(!Se){e?.remove();return}e||(e=document.createElement("div"),e.id="muse-mobile-toast",e.className="toast",document.body.appendChild(e)),e.textContent=Se}function ee(e){return(e||"M").trim().slice(0,1).toUpperCase()}function ft(e){try{localStorage.setItem(Je,e)}catch{}}function vt(){try{return localStorage.getItem(Je)}catch{return null}}function He(){return[...x?.accounts??[]].sort((t,n)=>+!!n.pinned-+!!t.pinned)}function Z(){const e=He();if(e.length===0){r=null;return}if(r&&e.some(n=>n.id===r))return;const t=vt();if(t&&e.some(n=>n.id===t)){r=t;return}if(x?.activeAccountId&&e.some(n=>n.id===x.activeAccountId)){r=x.activeAccountId;return}r=e[0].id}function ae(){return h?C.connected&&C.hostOnline?"ok":C.connected?"warn":"err":""}function me(e){return e.botState==="needs_auth"?"warn":e.botState==="working"?"working":e.authState==="authenticated"?"ok":e.authState==="logged_out"?"err":""}function Le(e){const t=e.quotaDetail;if(t){const s=t.planUsedPercent??e.quotaPercent??0;return s>=99&&t.extraLabel?{pct:t.extraUsedPercent??0,label:`Base full · Extra ${t.extraUsedPercent??0}%`,isExtra:!0}:{pct:s,label:`${t.planLabel||"Base"} ${s}%`,isExtra:!1}}const n=e.quotaPercent??0;return{pct:n,label:e.quotaText||(e.quotaPercent!=null?`Used ${n}%`:"Online"),isExtra:!1}}function Y(e){e.style.height="auto",e.style.height=`${Math.min(118,Math.max(32,e.scrollHeight))}px`}function et(e){const t=H.get(e.id),n=ye.get(e.id),s=[...t?.messages??[]];n&&Date.now()-n.atMs<45e3&&(s.some(g=>g.role==="user"&&g.content.trim()===n.text.trim())||s.push({role:"user",content:n.text}));const i=!!(t?.isGenerating||e.botState==="working"),c=!!(t?.hasPendingApproval||e.botState==="needs_auth"),o=String(t?.approvalDetail||"").trim(),p=s.reduce((u,g)=>u+(g.images?.length||0)*100+(g.videos?.length||0)*10+(g.links?.length||0),0),f=`${e.id}|${i?1:0}|${c?1:0}|${o.slice(0,40)}|${s.length}|${p}|${s[s.length-1]?.content.slice(-80)||""}|${t?1:0}`;if(!t&&s.length===0)return{fp:f,isWorking:i,needsApproval:c,approvalDetail:o,html:`
        <div class="skeleton-wrap">
          <div class="skel-bubble" style="width:68%;align-self:flex-start"></div>
          <div class="skel-bubble" style="width:52%;align-self:flex-end"></div>
          <div class="skel-bubble" style="width:76%;align-self:flex-start;height:66px"></div>
        </div>
      `};const a=s.length===0?`<div class="empty-state">
          <div>No messages in this chat yet — send one to get started</div>
          <button class="btn sm" id="btn-sync-history-empty" style="margin-top:12px">↻ Re-sync history</button>
        </div>`:`<div class="history-top-bar">
            <button class="history-pill-btn" id="btn-load-earlier">↑ Load earlier history</button>
          </div>`+s.map((u,g)=>{const L=(g>0?s[g-1].role:null)!==u.role,T=Array.isArray(u.images)&&u.images.length>0?`<div class="msg-imgs">${u.images.map($=>_e($)).filter(Boolean).map($=>`<img class="msg-img" src="${l($)}" alt="" loading="lazy" />`).join("")}</div>`:"",S=Array.isArray(u.videos)&&u.videos.length>0?`<div class="msg-videos">${u.videos.map($=>{const q=_e($.poster),ve=$.url&&/^https?:\/\/[^\s"'<>]+$/i.test($.url)?$.url:"";return ve?`<div class="msg-video-card"><video class="msg-video" controls playsinline preload="metadata"${q?` poster="${l(q)}"`:""} src="${l(ve)}"></video></div>`:`<div class="msg-video-card">${q?`<img class="msg-img" src="${l(q)}" alt="" loading="lazy" />`:""}<div class="msg-video-badge">🎬 视频已生成 · 可在电脑端查看或下载原片</div></div>`}).join("")}</div>`:"",w=Array.isArray(u.links)&&u.links.length>0?`<div class="msg-links">${u.links.filter($=>$&&typeof $.url=="string"&&/^https?:\/\/[^\s"'<>]+$/i.test($.url)).map($=>`<a class="msg-link-chip" href="${l($.url)}" target="_blank" rel="noopener noreferrer">🔗 ${l($.label||$.url)}</a>`).join("")}</div>`:"",y=u.content?Qe(u.content):"",I=u.role==="user"?"user":"assistant",E=L?I==="assistant"?`<div class="msg-sender">
                    <span class="msg-mini-av">${e.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(ee(e.alias))}</span>
                    <span>${l(e.alias)}</span>
                  </div>`:'<div class="msg-sender user-side"><span>Me</span></div>':"";return`
            <div class="msg-row ${I}">
              ${E}
              <div class="bubble">${y}${T}${S}${w}</div>
            </div>
          `}).join("");return{fp:f,isWorking:i,needsApproval:c,approvalDetail:o,html:a+(i?`<div class="msg-row assistant">
        <div class="bubble" style="display:inline-flex;align-items:center;gap:9px;color:var(--text-muted)">
          <span class="typing-dots"><i></i><i></i><i></i></span>
          <span style="font-size:13.5px">Muse is thinking…</span>
          <button class="btn-stop-gen" id="btn-stop-generation" type="button">■ Stop</button>
        </div>
      </div>`:"")}}function tt(e){const t=e?.messages??[],n=t[t.length-1],s=`${e?.id||""}|${t.length}|${n?.status||""}|${n?.content.slice(-80)||""}`;if(t.length===0)return{fp:s,html:'<div class="empty-state">No messages in this group chat yet — @ a member below or just send one</div>'};const i=t.map(c=>{const o=c.role==="user",p=c.status==="streaming"||c.status==="pending"?'<span class="badge working"><span class="pulse-dot"></span>Replying…</span>':c.status==="error"||c.status==="needs_auth"?`<span class="badge err">${c.status==="needs_auth"?"Awaiting authorization":"Failed"}</span>`:"";return`
        <div class="msg-row ${o?"user":"assistant"}">
          ${o?"":`<div class="msg-sender">${l(c.senderName)} ${p}</div>`}
          <div class="bubble">${Qe(c.content||c.error||(c.status==="pending"?"Waiting for a reply…":""))}</div>
        </div>
      `}).join("");return{fp:s,html:i}}function D(){const e=h?C.hostOnline?`${h.config.mode==="relay"?"E2EE":"LAN"}${C.latencyMs!=null?` · ${C.latencyMs}ms`:""}`:C.error?"Reconnecting…":"Connecting…":"Phone Link";return`
    <div class="brand-bar">
      <div class="brand-bar-left">
        <img class="brand-mini-ico" src="./icon-192.png" alt="" />
        <span class="brand-title">Muse Switcher</span>
      </div>
      <div class="brand-bar-right">
        ${h?`<button class="brand-status-pill ${v==="relay_settings"?"active":""}" id="btn-open-relay-settings" title="Relay Phone Link connection settings" aria-label="Relay connection settings">
                <span class="conn-dot ${ae()}"></span>
                <span id="brand-status-text">${l(e)}</span>
              </button>`:`<span class="brand-status-pill">
                <span class="conn-dot ${ae()}"></span>
                <span>${l(e)}</span>
              </span>`}
        <a class="brand-gh-link" href="${Xe}" target="_blank" rel="noopener noreferrer" title="Muse Switcher GitHub" aria-label="GitHub open-source repo">
          ${ht}
        </a>
      </div>
    </div>
  `}function G(){if(!h)return"";const e=x?.groups.length??0,t=v==="account_chat",n=v==="spaces",s=v==="groups"||v==="group_chat",i=v==="account_settings";return`
    <nav class="bottom-tabbar" aria-label="Muse navigation">
      <button class="tabbar-btn ${t?"active":""}" data-nav-tab="account_chat">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>
        <span>Chat</span>
      </button>
      <button class="tabbar-btn ${n?"active":""}" data-nav-tab="spaces">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="7" height="7" x="3" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="14" rx="1.5"/><rect width="7" height="7" x="3" y="14" rx="1.5"/></svg>
        <span>Spaces</span>
      </button>
      <button class="tabbar-btn ${s?"active":""}" data-nav-tab="groups">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
        ${e>0?`<span class="tabbar-badge">${e}</span>`:""}
        <span>Group chat</span>
      </button>
      <button class="tabbar-btn ${i?"active":""}" data-nav-tab="account_settings">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>
        <span>Account settings</span>
      </button>
    </nav>
  `}function bt(){if(!A)return"";const e=r?x?.accounts.find(i=>i.id===r):null,t=r?fe.get(r):null,n=t?.threads??[],s=t?.newSideChatLabel?`+ ${t.newSideChatLabel.replace(/^\+\s*/,"")}`:"+ New chat";return`
    <div class="switcher-backdrop" id="threads-backdrop"></div>
    <div class="switcher-sheet" role="dialog" aria-modal="true" aria-label="Side chats & conversations">
      <div class="sheet-grabber-wrap" id="btn-close-threads">
        <div class="sheet-grabber"></div>
      </div>
      <div class="switcher-panel-head">
        <div class="switcher-panel-title">
          <span>Side chats · ${l(e?.alias||"Muse")}</span>
        </div>
        <div style="display:flex;gap:6px;align-items:center">
          <button class="btn sm" id="btn-drawer-new-chat" data-new-side-label="${l(t?.newSideChatLabel||"")}">${l(s)}</button>
          <button class="icon-btn" id="btn-drawer-refresh-threads" style="width:30px;height:30px" title="Refresh side chat list" aria-label="Refresh side chats">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
      <div class="switcher-list">
        ${Ae&&n.length===0?'<div class="empty-state" style="padding:24px 12px">Opening and syncing the side chat list from the desktop…</div>':n.length===0?`<div class="empty-state" style="padding:20px 12px">
                  <div>No side chat entries found — tap ↻ at the top right to retry, or use the buttons below to open the main chat, Spaces, or Account settings</div>
                </div>`:n.map((i,c)=>`
                  <button class="thread-item ${i.active?"active":""}" data-select-thread-idx="${c}" data-thread-href="${l(i.href||"")}" data-thread-label="${l(i.title)}">
                    <div class="thread-ico">
                      ${i.isSideChat?'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>':'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>'}
                      ${i.unread?'<span class="unread-dot" style="top:-2px;right:-2px"></span>':""}
                    </div>
                    <div class="thread-meta">
                      <div class="thread-title">${l(i.title)}</div>
                      ${i.preview?`<div class="thread-sub">${l(i.preview)}</div>`:""}
                    </div>
                    ${i.active?'<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--primary)" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>':""}
                  </button>
                `).join("")}
      </div>
      <div class="switcher-foot">
        <button class="sw-foot-btn" id="btn-drawer-go-main">💬 Main chat</button>
        <button class="sw-foot-btn" id="btn-drawer-go-spaces">🗂️ Spaces</button>
        <button class="sw-foot-btn" id="btn-drawer-go-acc-settings">⚙️ Account settings</button>
      </div>
    </div>
  `}function yt(){return`
    <header class="app-header">
      ${D()}
      <div class="header-main-row">
        <div class="header-left">
          <div class="avatar sm" style="background:transparent"><img src="./icon-192.png" alt="Muse Switcher" /></div>
          <div>
            <div class="header-title">Phone Link · Pair computer</div>
            <div class="header-sub">Manage all Muse accounts on your computer from your phone</div>
          </div>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      <div class="card">
        <h2>Scan the QR code or paste a pairing link</h2>
        <p>On the desktop, open Muse Switcher and turn on “Phone Link” in the top bar, then scan the QR code with your phone camera to connect automatically — or paste a pairing link below:</p>
        <div class="field">
          <label for="pair-url-input">Full pairing link (tap “Copy pairing link” on the desktop)</label>
          <textarea id="pair-url-input" rows="3" autocapitalize="none" autocorrect="off" placeholder="Paste the full link copied from the desktop (must contain #pair=... or #relay=...&room=...&key=...)"></textarea>
        </div>
        <button id="btn-pair-submit" class="btn primary" style="width:100%">Connect to desktop</button>
      </div>
      <div class="card">
        <h2>Tips</h2>
        <p>• <strong>LAN / Tailscale direct connection</strong>: Phone and computer on the same Wi-Fi (or Tailscale) connect with zero setup.</p>
        <p>• <strong>Remote connection over 4G/5G</strong>: Set a free Cloudflare Worker relay address on the desktop — all chats are sent with AES-256-GCM end-to-end encryption.</p>
        <p style="margin-bottom:0">• <strong>Credential safety</strong>: For home-screen PWA compatibility the pairing key is kept in this browser's local storage (<code>localStorage</code>). On a shared device or after screen sharing, use "Reset pairing key" on the desktop to invalidate the old token immediately.</p>
      </div>
    </main>
  `}function z(){if(!M)return"";const e=He();return`
    <div class="switcher-backdrop" id="switcher-backdrop"></div>
    <div class="switcher-sheet" role="dialog" aria-modal="true" aria-label="Switch Muse account">
      <div class="sheet-grabber-wrap" id="btn-close-sheet">
        <div class="sheet-grabber"></div>
      </div>
      <div class="switcher-panel-head">
        <div class="switcher-panel-title">
          <span class="conn-dot ${ae()}"></span>
          <span>Switch Muse account (${e.length})</span>
        </div>
        <button class="icon-btn" id="btn-sw-refresh" style="width:30px;height:30px" title="Sync status & quota" aria-label="Sync status">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
        </button>
      </div>
      ${e.length>0?`<div class="avatar-rail">
              ${e.map(t=>`
                    <button class="avatar-rail-btn ${v==="account_chat"&&r===t.id?"active":""}" data-switch-account="${l(t.id)}">
                      <div class="sw-av-wrap">
                        <div class="avatar lg">${t.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(ee(t.alias))}</div>
                        <span class="sw-status-dot ${me(t)}"></span>
                      </div>
                      <span class="avatar-rail-name">${l(t.alias)}</span>
                    </button>
                  `).join("")}
            </div>`:""}
      <div class="switcher-list">
        ${e.length===0?'<div class="empty-state" style="padding:20px 10px">No accounts yet — add one on the desktop first</div>':e.map(t=>{const n=v==="account_chat"&&r===t.id,s=Le(t),i=t.botState==="needs_auth"?'<span class="badge warn">Awaiting authorization</span>':t.botState==="working"?'<span class="badge working"><span class="pulse-dot"></span>Working</span>':"";return`
                    <button class="switcher-item ${n?"active":""}" data-switch-account="${l(t.id)}">
                      <div class="sw-meta">
                        <div class="sw-name-row">
                          <span class="sw-name">${t.pinned?"📌 ":""}${l(t.alias)}</span>
                          ${i}
                        </div>
                        <div class="sw-quota-mini">
                          <div class="quota-bar"><div class="quota-fill ${s.isExtra?"extra":s.pct>=98?"full":""}" style="width:${Math.min(100,Math.max(0,s.pct))}%"></div></div>
                          <span>${l(s.label)}</span>
                        </div>
                      </div>
                      ${n?'<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--primary)" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>':""}
                    </button>
                  `}).join("")}
      </div>
      <div class="switcher-foot">
        <button class="sw-foot-btn" id="btn-sw-best">⚡ Most quota</button>
        <button class="sw-foot-btn ${v==="account_settings"?"active":""}" id="btn-sw-acc-settings">⚙️ Account settings</button>
        <button class="sw-foot-btn ${v==="relay_settings"?"active":""}" id="btn-sw-relay-conn">🔗 Relay connection</button>
      </div>
    </div>
  `}function nt(){const e=He(),t=e.find(i=>i.id===r)||e[0]||null,n=e.some(i=>i.botState==="needs_auth"),s=e.length;return`
    <button class="composer-av-btn" data-open-switcher="1" aria-expanded="${M?"true":"false"}" aria-label="Switch Muse account">
      <div class="composer-av-circle">
        ${t?.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(ee(t?.alias||"M"))}
      </div>
      ${n?'<span class="composer-av-badge warn">!</span>':s>1?`<span class="composer-av-badge">${s}</span>`:""}
    </button>
  `}function wt(e){const t=e?x?.accounts.find(f=>f.id===e):null;if(!t)return`
      <header class="app-header">
        ${D()}
        <div class="header-main-row">
          <div class="header-left">
            <span class="conn-dot ${ae()}"></span>
            <div>
              <div class="header-title">Syncing accounts</div>
              <div class="header-sub">${l(C.error||"Connecting to the desktop…")}</div>
            </div>
          </div>
          <div class="header-actions">
            <button class="icon-btn" id="btn-refresh-snapshot" aria-label="Refresh">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
            </button>
          </div>
        </div>
      </header>
      <main class="main-scroll">
        <div class="empty-state">${x?"No Muse accounts added on the desktop yet":"Connecting to Muse Switcher on the desktop…"}</div>
      </main>
      ${G()}
      ${z()}
    `;const n=et(t);U=n.fp;const s=x?.quickPrompts??[],i=Le(t),o=!!fe.get(t.id)?.threads?.some(f=>f.unread),p=n.isWorking?"Muse is replying…":C.error?C.error:i.label;return`
    <header class="app-header">
      ${D()}
      <div class="header-main-row">
        <button class="icon-btn hamburger-btn" id="btn-open-threads" title="Side chats & conversations" aria-label="Side chat list">
          <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><line x1="3" y1="6" x2="21" y2="6"/><line x1="3" y1="12" x2="16" y2="12"/><line x1="3" y1="18" x2="21" y2="18"/></svg>
          ${o?'<span class="unread-dot"></span>':""}
        </button>
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${t.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(ee(t.alias))}</div>
            <span class="sw-status-dot ${me(t)}"></span>
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">${l(t.alias)}</span>
              <svg class="header-chevron ${M?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub" id="chat-header-sub">${l(p)}</div>
          </div>
        </button>
        <div class="header-actions">
          <button class="btn sm" id="btn-handoff-chat" title="Continue with context on the account with the most quota">↪ Continue</button>
          <button class="icon-btn" id="btn-new-chat" title="New chat" aria-label="New chat">
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>
          </button>
          <button class="icon-btn" id="btn-refresh-chat" title="Refresh messages" aria-label="Refresh messages">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <div id="approval-banner-slot">
      ${Ze(n.needsApproval,n.approvalDetail)}
    </div>
    <div class="chat-messages" id="chat-messages-scroll">${n.html}</div>
    ${Q&&s.length?`<div class="quick-chips">
            ${s.map(f=>`<button class="chip" data-quick-prompt="${l(f.content)}">${l(f.label)}</button>`).join("")}
          </div>`:""}
    ${N.length>0?`<div class="pending-photos-bar">
            ${N.map((f,a)=>`<div class="pending-photo-item">
                  <img src="${l(f.dataUrl)}" alt="" />
                  <button type="button" class="pending-photo-del" data-remove-photo="${a}" aria-label="移除图片">✕</button>
                </div>`).join("")}
          </div>`:""}
    <div class="composer-bar">
      ${nt()}
      <div class="composer-pill">
        <input type="file" id="chat-photo-input" accept="image/*" multiple hidden />
        <button class="composer-inline-btn" id="btn-pick-photo" type="button" title="发送图片" aria-label="发送图片">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="8.5" cy="8.5" r="1.5"/><path d="m21 15-5-5L5 21"/></svg>
        </button>
        ${s.length?`<button class="composer-inline-btn ${Q?"active":""}" id="btn-toggle-prompts" title="Shortcuts" aria-label="Shortcuts">
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="m12 3-1.9 5.8a2 2 0 0 1-1.3 1.3L3 12l5.8 1.9a2 2 0 0 1 1.3 1.3L12 21l1.9-5.8a2 2 0 0 1 1.3-1.3L21 12l-5.8-1.9a2 2 0 0 1-1.3-1.3L12 3Z"/></svg>
              </button>`:""}
        <textarea id="chat-input" class="composer-input" rows="1" enterkeyhint="send" placeholder="Message ${l(t.alias)}…"></textarea>
        <button id="btn-send-chat" class="send-btn" ${K?"disabled":""} aria-label="Send">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="19" x2="12" y2="5"/><polyline points="5 12 12 5 19 12"/></svg>
        </button>
      </div>
    </div>
    ${V?`<div class="img-lightbox" id="img-lightbox">
            <button type="button" class="img-lightbox-close" id="btn-close-lightbox" aria-label="关闭预览">✕</button>
            <img src="${l(V)}" alt="" />
          </div>`:""}
    ${G()}
    ${bt()}
    ${z()}
  `}function kt(e){ke=mt();const n=`<script>
(function(){
var __nonce = ${JSON.stringify(ke)};
document.addEventListener("click", function(ev) {
  var t = ev.target && ev.target.closest ? ev.target.closest('[data-muse-act-id], a, button, [role="button"], [role="tab"], [role="switch"], input[type="checkbox"]') : null;
  if (!t) return;
  var actId = t.getAttribute("data-muse-act-id") || "";
  var label = ((t.innerText || t.getAttribute("aria-label") || t.getAttribute("title") || "") + "").replace(/\\s+/g, " ").trim().slice(0, 80);
  if (actId || label) {
    ev.preventDefault();
    ev.stopPropagation();
    window.parent.postMessage({ type: "__muse_phone_space_act__", nonce: __nonce, actId: actId, label: label }, "*");
  }
}, true);
})();
<\/script>`,s=`<style>
  *, *::before, *::after { box-sizing: border-box !important; }
  html, body {
    margin: 0 !important;
    padding: 12px 14px 36px !important;
    width: 100% !important;
    max-width: 100vw !important;
    height: auto !important;
    min-height: 100% !important;
    overflow-x: hidden !important;
    overflow-y: auto !important;
    -webkit-overflow-scrolling: touch !important;
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
  }
  .sr-only, .visually-hidden, [hidden] { display: none !important; }
  img, video, svg, canvas, table, pre { max-width: 100% !important; height: auto; }
  table { display: block; overflow-x: auto; -webkit-overflow-scrolling: touch; }
  pre { overflow-x: auto; white-space: pre-wrap; word-break: break-word; }
  @media (max-width: 600px) {
    [style*="min-width"] { min-width: 0 !important; }
    [style*="grid-template-columns"] { grid-template-columns: minmax(0, 1fr) !important; }
  }
  a, button, [role="button"], [role="tab"], [data-muse-act-id] {
    cursor: pointer !important;
    -webkit-tap-highlight-color: rgba(0, 100, 224, 0.14);
  }
</style>`;if(e.spaceIsFullDoc&&e.spaceHtml){let S=De(e.spaceHtml,!0);const w='<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=yes" />';return/<head[^>]*>/i.test(S)?S=S.replace(/<head([^>]*)>/i,`<head$1>${w}${s}`):S=`${w}${s}${S}`,/<\/body>/i.test(S)?S=S.replace(/<\/body>/i,`${n}</body>`):S+=n,S}const i=(e.spaceCss||"").replace(/<\/style/gi,"<\\/style"),c=De(e.spaceHtml||"",!1),o=(e.spaceLinks??[]).filter(S=>/^https?:\/\//i.test(S)).slice(0,16).map(S=>`<link rel="stylesheet" href="${l(S)}" />`).join(`
`),p=/^https?:\/\//i.test(e.spaceBaseUrl||"")?e.spaceBaseUrl:/^https?:\/\//i.test(e.url||"")?e.url:"https://muse.ai/",f=e.spaceHtmlClass?` class="${l(e.spaceHtmlClass)}"`:"",a=e.spaceHtmlTheme?` data-theme="${l(e.spaceHtmlTheme)}"`:"",d=e.spaceHtmlStyle?` style="${l(e.spaceHtmlStyle)}"`:"",u=Pe(e.spaceBg),g=Pe(e.spaceColor),L=!u||u==="rgba(0, 0, 0, 0)"||u==="transparent"?"":`background:${u};`,T=g?`color:${g};`:"";return`<!doctype html>
<html${f}${a}${d}>
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=yes" />
<base href="${l(p)}" target="_blank" />
${o}
<style>${i}</style>
${s}
<style>
  html, body { ${L} ${T} }
  body > div, body > main, body > section {
    max-width: 100% !important;
    height: auto !important;
    min-height: 0 !important;
    position: static !important;
    transform: none !important;
  }
</style>
</head>
<body>
${c}
${n}
</body>
</html>`}function $t(){const e=r?x?.accounts.find(o=>o.id===r):null;if(se!==!1&&r){const o=be.get(r),p=Ee(o?.snapshotDataUrl),f=!!p;return`
      <header class="app-header">
        ${D()}
        <div class="header-main-row">
          <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
            <div class="sw-av-wrap">
              <div class="avatar sm">${e?.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(ee(e?.alias||"M"))}</div>
              ${e?`<span class="sw-status-dot ${me(e)}"></span>`:""}
            </div>
            <div style="min-width:0;text-align:left">
              <div class="header-title-row">
                <span class="header-title">Spaces · ${l(e?.alias||"Muse")}</span>
                <svg class="header-chevron ${M?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
              </div>
              <div class="header-sub">Muse mobile page sync · tap and swipe to control it directly</div>
            </div>
          </button>
          <div class="header-actions">
            <button class="icon-btn" id="btn-mirror-back" title="Back to previous page" aria-label="Back">
              <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
            </button>
            <button class="icon-btn" id="btn-mirror-refresh" title="Refresh view" aria-label="Refresh view">
              <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
            </button>
          </div>
        </div>
      </header>
      <div class="space-full-wrap" style="background:#f5f7fa;touch-action:none">
        ${f?`<div id="mobile-mirror-stage" style="position:relative;width:100%;height:100%;display:flex;align-items:center;justify-content:center;overflow:hidden;touch-action:none;user-select:none;-webkit-user-select:none">
                <img id="mobile-mirror-img" src="${l(p)}" alt="Muse Space" draggable="false" style="max-width:100%;max-height:100%;width:auto;height:auto;display:block;pointer-events:none;background:#fff" />
              </div>`:`<div class="empty-state" style="padding:36px 20px">
                <div style="font-size:14px;font-weight:600;margin-bottom:6px">Loading ${l(e?.alias||"Muse")} mobile Space…</div>
                <div style="font-size:12px;color:var(--text-muted)">The first open syncs this account’s Muse mobile page — about 2–3 seconds</div>
              </div>`}
        <div id="mobile-mirror-busy" class="space-mirror-progress" style="display:${ce?"block":"none"}">
          <div class="space-mirror-progress-bar"></div>
        </div>
      </div>
      ${G()}
      ${z()}
    `}if(B&&B.accountId===r){const o=B,p=o.tabs??[],f=o.items??[],a=o.actions??[],d=o.messages??[],u=(o.spaceHtml||"").trim(),g=/<(?:img|svg|table|canvas|h1|h2|h3|article|section|button)/i.test(u),k=typeof o.visibleTextLen=="number"?o.visibleTextLen:u.replace(/<[^>]+>/g,"").trim().length,L=u.length>=40&&(k>=10||g||!!o.spaceIsFullDoc),T=Ee(o.snapshotDataUrl),S=!!T,w=o.diag?`Source: ${o.diag.source||"main"} · Child frames: ${o.diag.childFrames??0}/${o.diag.iframeCount??0}`:"";return`
      <header class="app-header">
        ${D()}
        <div class="header-main-row">
          <div class="header-left">
            <button class="icon-btn" id="btn-back-spaces-list" aria-label="Back to Spaces list">
              <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
            </button>
            <div style="min-width:0">
              <div class="header-title">${l(o.title)}</div>
              <div class="header-sub">${l(e?.alias||"Muse")} · Space</div>
            </div>
          </div>
          <div class="header-actions">
            ${o.hasComposer||d.length>0?'<button class="btn sm primary" id="btn-space-open-chat">💬 Chat</button>':""}
            <button class="icon-btn" id="btn-refresh-space-detail" title="Refresh Space" aria-label="Refresh Space">
              <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
            </button>
          </div>
        </div>
      </header>
      ${L?`<div class="space-full-wrap">
              <iframe id="space-live-iframe" class="space-full-iframe" sandbox="allow-scripts"></iframe>
              ${F||j?'<div class="space-mirror-busy"><span class="space-mirror-busy-pill">Syncing Space…</span></div>':""}
            </div>`:S?`<div class="space-full-wrap" style="overflow-y:auto;-webkit-overflow-scrolling:touch">
                <div class="space-snap-stage" id="space-mirror-stage" style="width:100%">
                  <img class="space-mirror-img" id="space-mirror-img" src="${l(T)}" alt="${l(o.title)}" draggable="false" />
                </div>
                ${F||j?'<div class="space-mirror-busy"><span class="space-mirror-busy-pill">Syncing Space…</span></div>':""}
              </div>`:`<main class="main-scroll">
                ${p.length>0?`<div class="sub-tabs">
                        ${p.map(y=>`<button class="sub-tab ${y.active?"active":""}" data-open-space-href="${l(y.href||"")}" data-open-space-label="${l(y.label)}">${l(y.label)}</button>`).join("")}
                      </div>`:""}
                ${a.length>0?`<div class="action-pills">
                        ${a.slice(0,6).map(y=>`<button class="chip" data-space-action="${l(y.label)}">${l(y.label)}</button>`).join("")}
                      </div>`:""}
                ${f.length>0?`<div class="spaces-list" style="margin-bottom:12px">
                        ${f.map(y=>`
                          <button class="space-card" data-open-space-href="${l(y.href||"")}" data-open-space-label="${l(y.title)}">
                            <div class="space-card-meta">
                              <div class="space-card-title">${l(y.title)}</div>
                              ${y.subtitle?`<div class="space-card-sub">${l(y.subtitle)}</div>`:""}
                            </div>
                            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2"><polyline points="9 18 15 12 9 6"/></svg>
                          </button>
                        `).join("")}
                      </div>`:""}
                <div class="card">
                  <h2>${l(o.title)}</h2>
                  <p style="margin-bottom:10px">This Space is still loading on the desktop. Tap below to sync again, or open it on the desktop first.</p>
                  ${w?`<p style="font-size:11px;color:var(--text-muted);margin-bottom:10px">${l(w)}</p>`:""}
                  <div style="display:flex;gap:8px">
                    <button class="btn primary sm" id="btn-refresh-space-empty" style="flex:1">↻ Sync again</button>
                    <button class="btn sm" id="btn-spaces-focus-desktop" style="flex:1">🖥️ Show on desktop</button>
                  </div>
                </div>
              </main>`}
      ${G()}
      ${z()}
    `}const t=r?Be.get(r):null,n=r?fe.get(r)?.spaces??[]:[],s=t?.items&&t.items.length>0?t.items.filter(o=>!o.isToggle&&o.title&&o.title.length>=2).slice(0,24).map((o,p)=>({id:o.href||`sp_item_${p}`,title:o.title,preview:o.subtitle||"",href:o.href||""})):[],i=(t?.spaces&&t.spaces.length>0?t.spaces:n.length>0?n:s)??[],c=t?.newSpaceLabel||"";return`
    <header class="app-header">
      ${D()}
      <div class="header-main-row">
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${e?.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(ee(e?.alias||"M"))}</div>
            ${e?`<span class="sw-status-dot ${me(e)}"></span>`:""}
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">Spaces · ${l(e?.alias||"Muse")}</span>
              <svg class="header-chevron ${M?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub">${i.length>0?`${i.length} spaces · tap to sync the page`:"Sync this account’s Muse Spaces"}</div>
          </div>
        </button>
        <div class="header-actions">
          ${c?`<button class="btn sm" id="btn-new-space" data-new-space-label="${l(c)}">+ New</button>`:""}
          <button class="icon-btn" id="btn-refresh-spaces" title="Refresh Spaces" aria-label="Refresh Spaces">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      ${j&&i.length===0?`<div class="skeleton-wrap">
              <div class="skel-bubble" style="width:100%;height:64px"></div>
              <div class="skel-bubble" style="width:100%;height:64px"></div>
              <div class="skel-bubble" style="width:100%;height:64px"></div>
            </div>`:i.length>0?`<div class="spaces-list">
                ${i.map(o=>`
                  <button class="space-card" data-open-space-href="${l(o.href||"")}" data-open-space-label="${l(o.title)}">
                    <div class="thread-ico">
                      <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="7" height="7" x="3" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="14" rx="1.5"/><rect width="7" height="7" x="3" y="14" rx="1.5"/></svg>
                      ${o.unread?'<span class="unread-dot" style="top:-2px;right:-2px"></span>':""}
                    </div>
                    <div class="space-card-meta">
                      <div class="space-card-title">${l(o.title)}</div>
                      ${o.preview?`<div class="space-card-sub">${l(o.preview)}</div>`:""}
                    </div>
                    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>
                  </button>
                `).join("")}
              </div>`:`<div class="card">
                <h2>${l(e?.alias||"Current account")} · Spaces</h2>
                <p>No spaces found in the sidebar yet. Sync again, or view the live page currently open on the desktop.</p>
                <div style="display:flex;gap:8px;margin-top:12px;flex-wrap:wrap">
                  <button class="btn primary sm" id="btn-spaces-reload" style="flex:1">↻ Reload Spaces</button>
                  <button class="btn sm" id="btn-spaces-live-current" style="flex:1">🖥️ View live desktop page</button>
                </div>
                <div style="margin-top:8px">
                  <button class="btn sm" id="btn-spaces-focus-desktop" style="width:100%">Switch to this account on the desktop</button>
                </div>
              </div>`}
    </main>
    ${G()}
    ${z()}
  `}function St(){const e=x?.groups??[];return`
    <header class="app-header">
      ${D()}
      <div class="header-main-row">
        <div class="header-left">
          <div>
            <div class="header-title">Multi-account group chat</div>
            <div class="header-sub">Supports @member mentions and @Muse auto account selection</div>
          </div>
        </div>
        <div class="header-actions">
          <button class="icon-btn" id="btn-refresh-snapshot" aria-label="Refresh">
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      ${e.length===0?'<div class="empty-state">No group chats created on the desktop yet — create one in “Group Chat Room” on the desktop</div>':`<div class="section-list">
              ${e.map(t=>`
                  <article class="group-card" data-open-group="${l(t.id)}">
                    <div class="acc-top">
                      <div class="avatar" style="background:linear-gradient(135deg,#6366f1,#8b5cf6)">G</div>
                      <div class="acc-meta">
                        <div class="acc-name-row">
                          <span class="acc-name">${l(t.name)}</span>
                          <span class="badge">${t.members.length} members</span>
                        </div>
                        <div class="acc-email">${l(t.lastPreview||`${t.messageCount} messages`)}</div>
                      </div>
                      <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>
                    </div>
                  </article>
                `).join("")}
            </div>`}
    </main>
    ${G()}
    ${z()}
  `}function Et(e){const t=pe.get(e)||x?.groups.find(i=>i.id===e),n=tt(t);he=n.fp;const s=t?.members??[];return`
    <header class="app-header">
      ${D()}
      <div class="header-main-row">
        <div class="header-left">
          <button class="icon-btn" id="btn-back-groups" aria-label="Back to group chat list">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
          </button>
          <div style="min-width:0">
            <div class="header-title">${l(t?.name||"Group chat")}</div>
            <div class="header-sub">${s.length} members · ${l(t?.workflowMode||"parallel")}</div>
          </div>
        </div>
        <div class="header-actions">
          <button class="icon-btn" id="btn-refresh-group" aria-label="Refresh group chat">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <div class="chat-messages" id="chat-messages-scroll">${n.html}</div>
    <div class="quick-chips">
      <button class="chip" data-mention="@Muse ">@Muse auto-select</button>
      ${s.map(i=>`<button class="chip" data-mention="@${l(i.name)} ">@${l(i.name)}</button>`).join("")}
    </div>
    <div class="composer-bar">
      ${nt()}
      <div class="composer-pill">
        <textarea id="group-input" class="composer-input" rows="1" enterkeyhint="send" placeholder="Message the group — @ a member or @Muse…"></textarea>
        <button id="btn-send-group" class="send-btn" ${K?"disabled":""} aria-label="Send">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="19" x2="12" y2="5"/><polyline points="5 12 12 5 19 12"/></svg>
        </button>
      </div>
    </div>
    ${G()}
    ${z()}
  `}function xt(){const e=r?x?.accounts.find(p=>p.id===r):null,t=e?.quotaDetail,n=e?Le(e):null,s=je.get(`${r||""}:settings`),i=s?.tabs??[],c=s?.items??[],o=s?.actions??[];return`
    <header class="app-header">
      ${D()}
      <div class="header-main-row">
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${e?.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(ee(e?.alias||"M"))}</div>
            ${e?`<span class="sw-status-dot ${me(e)}"></span>`:""}
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">${l(e?.alias||"Muse")} · Account settings</span>
              <svg class="header-chevron ${M?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub">${l(e?.email||"Single-account Muse web settings & quota sync")}</div>
          </div>
        </button>
        <div class="header-actions">
          <button class="icon-btn" id="btn-set-open-muse-settings" title="Re-sync Muse settings" aria-label="Sync settings">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      ${e?`<div class="card">
              <h2>${l(e.alias)} · Quota & quick controls</h2>
              ${e.email?`<div class="kv-row"><span>Linked email</span><span>${l(e.email)}</span></div>`:""}
              <div class="kv-row"><span>${l(t?.planLabel||"Base quota")}</span><span>${l(t?.planValue||n?.label||"-")}</span></div>
              ${t?.planSubtext?`<div class="kv-row"><span>Reset time</span><span>${l(t.planSubtext)}</span></div>`:""}
              ${t?.extraLabel?`<div class="kv-row"><span>${l(t.extraLabel)}</span><span>${l(t.extraValue||`${t.extraUsedPercent??0}%`)}</span></div>`:""}
              <div class="settings-quick-grid">
                <button class="settings-quick-btn" id="btn-set-refresh-quota">⚡ Sync quota</button>
                <button class="settings-quick-btn" id="btn-set-reload-web">🔄 Refresh page</button>
                <button class="settings-quick-btn" id="btn-set-focus-desktop">🖥️ Show on desktop</button>
                <button class="settings-quick-btn" id="btn-set-go-chat">💬 Back to chat</button>
              </div>
            </div>`:""}
      <div class="card">
        <h2>${l(e?.alias||"Current account")} · Muse web settings</h2>
        <p>${l(s?.url?s.url.replace(/^https?:\/\//,""):"Syncing this account's Muse web settings from the desktop…")}</p>
        ${i.length>0?`<div class="sub-tabs">
                ${i.map(p=>`<button class="sub-tab ${p.active?"active":""}" data-open-settings-href="${l(p.href||"")}" data-open-settings-label="${l(p.label)}">${l(p.label)}</button>`).join("")}
              </div>`:""}
        ${o.length>0?`<div class="action-pills">
                ${o.slice(0,6).map(p=>`<button class="chip" data-open-settings-label="${l(p.label)}">${l(p.label)}</button>`).join("")}
              </div>`:""}
        ${j&&!s?`<div class="skeleton-wrap">
                <div class="skel-bubble" style="width:100%;height:54px"></div>
                <div class="skel-bubble" style="width:100%;height:54px"></div>
              </div>`:c.length>0?`<div class="spaces-list">
                  ${c.slice(0,20).map(p=>`
                    <button class="space-card" data-open-settings-href="${l(p.href||"")}" data-open-settings-label="${l(p.title)}">
                      <div class="space-card-meta">
                        <div class="space-card-title">${l(p.title)}</div>
                        ${p.subtitle?`<div class="space-card-sub">${l(p.subtitle)}</div>`:""}
                      </div>
                      ${p.isToggle?`<span class="badge ${p.checked?"ok":""}">${p.checked?"On":"Off"}</span>`:'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2"><polyline points="9 18 15 12 9 6"/></svg>'}
                    </button>
                  `).join("")}
                </div>`:s?.summaryText?`<div class="summary-pre">${l(s.summaryText)}</div>`:'<p style="margin-bottom:0">No web settings items found for this account yet — tap ↻ at the top right to retry, or tap “Show on desktop” above to view them directly.</p>'}
      </div>
    </main>
    ${G()}
    ${z()}
  `}function Bt(){const e=h?.config;return`
    <header class="app-header">
      ${D()}
      <div class="header-main-row">
        <div class="header-left">
          <button class="icon-btn" id="btn-back-from-relay" aria-label="Back">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
          </button>
          <div>
            <div class="header-title">Muse Relay Link settings</div>
            <div class="header-sub">${l(C.hostOnline?"Desktop online":C.error||"Waiting to connect")}</div>
          </div>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      <div class="card">
        <h2>Phone Link connection status</h2>
        <div class="kv-row"><span>Connection method</span><span>${e?.mode==="relay"?"Public E2EE relay":"LAN / Tailscale direct connection"}</span></div>
        <div class="kv-row"><span>Target address</span><span>${l(e?.mode==="relay"?e.relayUrl:e?.hostUrl||"-")}</span></div>
        <div class="kv-row"><span>Host computer</span><span>${l(x?.hostName||"-")} (${l(x?.platform||"-")})</span></div>
        <div class="kv-row"><span>Desktop version</span><span>${x?.appVersion?`v${l(x.appVersion)}`:"-"}</span></div>
        <div class="kv-row"><span>Round-trip latency</span><span>${C.latencyMs!=null?`${C.latencyMs} ms`:"-"}</span></div>
        <div style="display:flex;gap:8px;margin-top:14px;flex-wrap:wrap">
          <button id="btn-copy-pair-url" class="btn" style="flex:1">Copy pairing link</button>
          <button id="btn-reconnect" class="btn primary" style="flex:1">Reconnect</button>
          <button id="btn-unpair" class="btn danger" style="flex:1">Unpair</button>
        </div>
      </div>
      <div class="card">
        <h2>About Muse Switcher</h2>
        <p style="margin-bottom:0">• <strong>iPhone Safari</strong>：Tap “Share” at the bottom → “Add to Home Screen” to open full-screen instantly and remember the pairing.<br/>• <strong>Open source</strong>：<a href="${Xe}" target="_blank" rel="noopener noreferrer" style="color:var(--primary);font-weight:600">github.com/fallahibagaskara/muse-switcher</a></p>
      </div>
    </main>
    ${G()}
    ${z()}
  `}function qe(e){if(v!=="account_chat"||r!==e)return!1;const t=x?.accounts.find(p=>p.id===e),n=document.getElementById("chat-messages-scroll");if(!t||!n)return!1;const s=et(t);if(s.fp===U)return!0;const i=n.scrollHeight-n.scrollTop-n.clientHeight<120;U=s.fp,n.innerHTML=s.html,it(),i&&(n.scrollTop=n.scrollHeight);const c=document.getElementById("chat-header-sub");if(c){const p=Le(t);c.textContent=s.isWorking?"Muse is replying…":`${p.label}${C.latencyMs!=null?` · ${C.latencyMs}ms`:""}`}const o=document.getElementById("approval-banner-slot");return o&&(o.innerHTML=Ze(s.needsApproval,s.approvalDetail),document.getElementById("btn-approve-pending")?.addEventListener("click",()=>void xe("allow")),document.getElementById("btn-deny-pending")?.addEventListener("click",()=>void xe("deny"))),document.getElementById("btn-stop-generation")?.addEventListener("click",()=>void at()),st(n),!0}function Lt(e){if(v!=="group_chat"||_!==e)return!1;const t=document.getElementById("chat-messages-scroll");if(!t)return!1;const n=pe.get(e)||x?.groups.find(c=>c.id===e),s=tt(n);if(s.fp===he)return!0;const i=t.scrollHeight-t.scrollTop-t.clientHeight<120;return he=s.fp,t.innerHTML=s.html,i&&(t.scrollTop=t.scrollHeight),!0}let Fe="";function m(e=!1){const t=document.getElementById("app");if(!t)return;const s=document.activeElement?.id||"",i=["chat-input","group-input","pair-url-input"],c=new Map;for(const f of i){const a=document.getElementById(f);a&&a.value&&c.set(f,a.value)}let o="";if(h?v==="group_chat"&&_?o=Et(_):v==="groups"?o=St():v==="spaces"?(Z(),o=$t()):v==="account_settings"?(Z(),o=xt()):v==="relay_settings"?o=Bt():(Z(),o=wt(r)):o=yt(),o===Fe){if(e){const f=document.getElementById("chat-messages-scroll");f&&(f.scrollTop=f.scrollHeight)}return}Fe=o,t.innerHTML=o;for(const[f,a]of c){const d=document.getElementById(f);d&&(d.value=a,d instanceof HTMLTextAreaElement&&Y(d),f===s&&d.focus())}const p=document.getElementById("chat-messages-scroll");p&&e&&(p.scrollTop=p.scrollHeight),Ct()}async function W(e=!0){if(h)try{const t=r,n=await h.rpc("relay.snapshot"),s=JSON.stringify({a:n.accounts.map(c=>[c.id,c.alias,c.authState,c.botState,c.quotaPercent,c.quotaText]),g:n.groups.map(c=>[c.id,c.messageCount])});x=n,Z();const i=!t&&!!r;i||!M&&s!==X&&v!=="account_chat"?(X=s,m(i)):s!==X&&(X=s,r&&!qe(r)&&!M&&m(!1)),v==="account_chat"&&r&&(!H.has(r)||r!==t)&&R(r,!0)}catch(t){e||b(t instanceof Error?t.message:"Refresh failed")}}async function R(e,t=!0){if(h)try{const n=H.has(e),s=await h.rpc("relay.getChat",{accountId:e});if(H.set(e,s),v==="account_chat"&&r===e){if(!qe(e))m(!n);else if(!n){const i=document.getElementById("chat-messages-scroll");i&&(i.scrollTop=i.scrollHeight)}}}catch(n){t||b(n instanceof Error?n.message:"Failed to load chat")}}async function we(e,t=!0){if(h)try{const n=pe.has(e),s=await h.rpc("relay.getGroup",{groupId:e});pe.set(e,s),v==="group_chat"&&_===e&&(Lt(e)||m(!n))}catch(n){t||b(n instanceof Error?n.message:"Failed to load group chat")}}function It(){Me&&window.clearInterval(Me);let e=0;Me=window.setInterval(()=>{!h||document.hidden||(e+=1,v==="account_chat"&&r?(R(r,!0),e%4===0&&W(!0)):v==="spaces"&&r&&se!==!1&&!ce&&!re?e%2===0&&P(r,"refresh",void 0,!0):v==="group_chat"&&_?we(_,!0):W(!0))},2400)}async function Re(e){Ke(),h?.destroy(),h=new pt(e,t=>{C=t;const n=document.getElementById("brand-status-text"),s=document.getElementById("btn-open-relay-settings");if(n&&s){const i=t.hostOnline?`${e.mode==="relay"?"E2EE":"LAN"}${t.latencyMs!=null?` · ${t.latencyMs}ms`:""}`:t.error?"Reconnecting…":"Connecting…";n.textContent=i;const c=s.querySelector(".conn-dot");c&&(c.className=`conn-dot ${ae()}`)}else{const i=document.querySelector(".conn-dot");i&&(i.className=`conn-dot ${ae()}`)}}),m(!1),await h.connect(),e.mode==="relay"?window.setTimeout(()=>void W(!0),450):await W(!1),It()}function Ce(e){if(r=e,ft(e),M=!1,A=!1,Q=!1,N=[],V=null,$e(),v==="spaces"){m(!1),se!==!1?P(e,"openSpaces"):ge(e,!1);return}if(v==="account_settings"){m(!1),ue(e,"settings",!1,{targetBucket:"settings"});return}v="account_chat",U="",m(!0),R(e,!1)}async function P(e,t,n,s=!1){if(!h||s&&(ce||re))return;ie&&(window.clearTimeout(ie),ie=null);const i=++te,c=o=>{ce=o;const p=document.getElementById("mobile-mirror-busy");p&&(p.style.display=o?"block":"none")};re=!0,s||c(!0);try{const o=be.get(e),p=t==="openSpaces"||t==="reload"?18e3:11e3,f=await h.rpc("relay.mobileMirror",{accountId:e,action:t,rx:n?.rx,ry:n?.ry,deltaY:n?.deltaY,lastHash:t==="refresh"?o?.frameHash:void 0},p);if(se=!0,s&&i<te)return;if(f.unchanged&&o){be.set(e,{...o,title:f.title||o.title,url:f.url||o.url});return}const a=!!o?.snapshotDataUrl,d=f.snapshotDataUrl?f:{...f,snapshotDataUrl:o?.snapshotDataUrl,frameHash:f.frameHash||o?.frameHash};if(be.set(e,d),!s&&i===te&&c(!1),v==="spaces"&&r===e){const u=document.getElementById("mobile-mirror-img"),g=Ee(d.snapshotDataUrl);u&&a&&g?(u.style.transition="",u.style.transform="",u.src=g):m(!1)}(t==="tap"||t==="openSpaces"||t==="back")&&(ie=window.setTimeout(()=>{ie=null,v==="spaces"&&r===e&&!ce&&!re&&P(e,"refresh",void 0,!0)},950))}catch(o){const p=o instanceof Error?o.message:String(o);/未知 Relay 指令|unknown/i.test(p)?(se=!1,v==="spaces"&&r===e&&(i===te&&c(!1),m(!1),ge(e,!1))):!s&&i===te&&b(p||"Space sync timed out — please try again")}finally{i===te&&(re=!1,s||c(!1))}}async function Ge(e,t=!0){if(h){Ae=!0,A&&m(!1);try{const n=await h.rpc("relay.listThreads",{accountId:e},18e3);fe.set(e,n),Array.isArray(n.spaces)&&n.spaces.length>0&&Be.set(e,{accountId:e,title:"Spaces",url:n.url,spaces:n.spaces,navTabs:n.navTabs,newSpaceLabel:n.newSpaceLabel})}catch(n){t||b(n instanceof Error?n.message:"Failed to sync side chat list")}finally{Ae=!1,(A||v==="account_chat")&&m(!1)}}}async function ge(e,t=!0){if(h){j=!0,v==="spaces"&&m(!1);try{const n=await h.rpc("relay.listSpaces",{accountId:e},2e4);Be.set(e,n)}catch(n){t||b(n instanceof Error?n.message:"Failed to sync the Spaces list")}finally{j=!1,v==="spaces"&&m(!1)}}}async function oe(e,t){if(!h||!r)return;const n=r,s=++le;ne+=1,F=!1,j=!0,de="native",b(t?`Opening “${t}”…`:"Syncing the current Space…",1600),B&&m(!1);try{const i=await h.rpc("relay.openSpace",{accountId:n,href:e||void 0,label:t||void 0,wantSnapshot:!1},3e4);if(s!==le||r!==n||v!=="spaces")return;B=i,i.messages&&i.messages.length>0&&H.set(n,{accountId:n,title:i.title,url:i.url,isGenerating:!!i.isGenerating,hasPendingApproval:!1,messages:i.messages})}catch(i){s===le&&b(i instanceof Error?i.message:"Failed to open Space")}finally{s===le&&(j=!1,m(!1))}}async function J(e,t){if(!h||!r||!B||F)return;const n=r,s=++ne,i=B.title,c=B.cropRect||void 0;F=!0,m(!1);try{const o=await h.rpc("relay.interactSpace",{accountId:n,action:e,title:i,cropRect:c,rx:t?.rx,ry:t?.ry,deltaY:t?.deltaY,actId:t?.actId,label:t?.label,wantSnapshot:t?.wantSnapshot??(de==="snapshot"||e==="snapshot")},26e3);if(s!==ne||r!==n||v!=="spaces")return;B=o,o.messages&&o.messages.length>0&&H.set(n,{accountId:n,title:o.title,url:o.url,isGenerating:!!o.isGenerating,hasPendingApproval:!1,messages:o.messages})}catch(o){s===ne&&b(o instanceof Error?o.message:"Failed to sync the page action")}finally{s===ne&&(F=!1,m(!1))}}async function Te(e,t){if(!h||!r)return;const n=r;A=!1,v="account_chat",b(`Switching to “${t||"Chat"}”…`,1400),m(!1);try{const s=await h.rpc("relay.selectThread",{accountId:n,href:e||void 0,label:t||void 0},22e3);H.set(n,s),U="",r===n&&v==="account_chat"&&m(!0)}catch(s){b(s instanceof Error?s.message:"Failed to switch side chat")}}async function ue(e,t,n=!0,s){if(h){j=!0,(v==="spaces"||v==="account_settings")&&m(!1);try{const i=await h.rpc("relay.navigateSection",{accountId:e,section:t,url:s?.url,clickLabel:s?.clickLabel},22e3),c=s?.targetBucket??(t==="settings"||v==="account_settings"?"settings":"spaces");je.set(`${e}:${c}`,i)}catch(i){n||b(i instanceof Error?i.message:"Failed to load page")}finally{j=!1,m(!1)}}}function O(e){if(M=!1,A=!1,Q=!1,V=null,e==="groups"){v="groups",_=null,m(!1),W(!0);return}if(e==="spaces"){Z(),$e(),v="spaces",m(!1),r&&(se!==!1?P(r,"openSpaces"):ge(r,!1));return}if(e==="account_settings"){Z(),v="account_settings",m(!1),r&&ue(r,"settings",!1,{targetBucket:"settings"});return}if(e==="relay_settings"){v="relay_settings",m(!1);return}if(Z(),v="account_chat",U="",m(!0),r){const t=r;h?.rpc("relay.navigateSection",{accountId:t,section:"chat"}).catch(()=>{}),R(t,!0)}}function st(e){e.querySelectorAll(".msg-img").forEach(t=>{t.addEventListener("click",()=>{const n=_e(t.getAttribute("src"));n&&(V=n,m(!1))})})}async function xe(e="allow"){if(!(!r||!h))try{const t=await h.rpc("relay.approvePending",{accountId:r,decision:e});b(e==="deny"?t?.denied?"Authorization denied":"Deny sent":t?.approved?"Authorization allowed":"Allow sent"),window.setTimeout(()=>r&&void R(r,!0),900)}catch(t){b(t instanceof Error?t.message:"Authorization failed")}}async function at(){if(!r||!h)return;const e=r;try{await h.rpc("relay.stopGeneration",{accountId:e}),b("已发送停止指令"),window.setTimeout(()=>r===e&&void R(e,!0),600)}catch(t){b(t instanceof Error?t.message:"停止失败")}}async function Mt(){if(!r||!h)return;const e=r,t=document.getElementById("btn-load-earlier");t&&(t.disabled=!0,t.textContent="Loading earlier history…");try{const n=await h.rpc("relay.loadEarlierChat",{accountId:e},2e4);H.set(e,n),v==="account_chat"&&r===e&&(U="",qe(e))}catch(n){b(n instanceof Error?n.message:"Failed to load earlier history"),t&&(t.disabled=!1,t.textContent="↑ Load earlier history")}}function it(){document.getElementById("btn-load-earlier")?.addEventListener("click",()=>void Mt()),document.getElementById("btn-sync-history-empty")?.addEventListener("click",()=>{r&&(b("Syncing this account’s history…",1600),U="",R(r,!1))})}function Ct(){it(),document.getElementById("btn-pair-submit")?.addEventListener("click",()=>{const a=document.getElementById("pair-url-input")?.value||"",d=Ye(a,window.location.origin);if(!d){/^wss?:\/\//i.test(a.trim())||a.includes(".workers.dev")?b("This is a bare relay address — go back to the desktop and tap “Copy public pairing link” (includes room ID and key), then paste it here",4e3):b("Pairing link not recognized — tap “Copy pairing link” on the desktop and paste the full link",3200);return}Ve(d),Re(d),b("Paired — connecting to the desktop…")}),document.querySelectorAll("[data-open-switcher]").forEach(a=>{a.addEventListener("click",()=>{A=!1,M=!M,m(!1)})}),document.getElementById("btn-open-threads")?.addEventListener("click",()=>{M=!1,A=!A,m(!1),A&&r&&Ge(r,!1)}),document.getElementById("threads-backdrop")?.addEventListener("click",()=>{A=!1,m(!1)}),document.getElementById("btn-close-threads")?.addEventListener("click",()=>{A=!1,m(!1)}),document.getElementById("btn-drawer-refresh-threads")?.addEventListener("click",()=>{r&&Ge(r,!1)}),document.getElementById("btn-open-relay-settings")?.addEventListener("click",()=>{O("relay_settings")}),document.getElementById("btn-back-from-relay")?.addEventListener("click",()=>{O("account_chat")}),document.getElementById("btn-drawer-new-chat")?.addEventListener("click",async a=>{if(!r||!h)return;const d=a.currentTarget?.dataset.newSideLabel||"";A=!1;try{d?(await Te("",d),b("New side chat started")):(await h.rpc("relay.newChat",{accountId:r}),H.delete(r),ye.delete(r),U="",b("New chat started"),m(!0),window.setTimeout(()=>r&&void R(r,!0),1200))}catch(u){b(u instanceof Error?u.message:"Failed to start a new chat")}}),document.querySelectorAll("[data-select-thread-idx]").forEach(a=>{a.addEventListener("click",()=>{Te(a.dataset.threadHref||"",a.dataset.threadLabel||"")})}),document.querySelectorAll("[data-open-muse-nav-label]").forEach(a=>{a.addEventListener("click",async()=>{if(!r)return;const d=a.dataset.openMuseNavHref||"",u=a.dataset.openMuseNavLabel||"";A=!1,/spaces|空间/i.test(d+" "+u)?O("spaces"):/settings|设置/i.test(d+" "+u)?O("account_settings"):(v="spaces",m(!1),await ue(r,"openItem",!1,{url:d,clickLabel:u,targetBucket:"spaces"}))})}),document.getElementById("btn-drawer-go-main")?.addEventListener("click",()=>{Te("https://muse.ai/","Main chat")}),document.getElementById("btn-drawer-go-spaces")?.addEventListener("click",()=>O("spaces")),document.getElementById("btn-drawer-go-acc-settings")?.addEventListener("click",()=>O("account_settings")),document.querySelectorAll("[data-nav-tab]").forEach(a=>{a.addEventListener("click",()=>{const d=a.dataset.navTab;d&&O(d)})}),document.getElementById("btn-refresh-spaces")?.addEventListener("click",()=>{r&&ge(r,!1)}),document.getElementById("btn-spaces-reload")?.addEventListener("click",()=>{r&&ge(r,!1)}),document.getElementById("btn-spaces-live-current")?.addEventListener("click",()=>{oe("","")}),document.getElementById("btn-new-space")?.addEventListener("click",a=>{const d=a.currentTarget?.dataset.newSpaceLabel||"New space";oe("",d)}),document.getElementById("btn-back-spaces-list")?.addEventListener("click",()=>{$e(),m(!1)}),document.getElementById("btn-refresh-space-detail")?.addEventListener("click",()=>{B&&J("refresh")}),document.getElementById("btn-refresh-space-empty")?.addEventListener("click",()=>{B&&oe(B.url||"",B.title||"")}),document.getElementById("btn-toggle-space-view")?.addEventListener("click",()=>{B&&(de==="snapshot"?(de="native",m(!1)):(de="snapshot",B.snapshotDataUrl?m(!1):J("snapshot",{wantSnapshot:!0})))}),document.getElementById("btn-mirror-back")?.addEventListener("click",()=>{r&&P(r,"back")}),document.getElementById("btn-mirror-refresh")?.addEventListener("click",()=>{r&&P(r,"reload")});const e=document.getElementById("mobile-mirror-stage");if(e){let a=0,d=0,u=!1,g=0;const k=(w,y)=>{const E=(document.getElementById("mobile-mirror-img")||e).getBoundingClientRect();return E.width<20||E.height<20?null:{rx:Math.max(0,Math.min(1,(w-E.left)/E.width)),ry:Math.max(0,Math.min(1,(y-E.top)/E.height)),rect:E}},L=(w,y)=>{const I=e.getBoundingClientRect(),E=document.createElement("span");E.className="space-tap-dot",E.style.left=`${w-I.left}px`,E.style.top=`${y-I.top}px`,e.appendChild(E),window.setTimeout(()=>E.remove(),420)};e.addEventListener("touchstart",w=>{if(w.touches.length!==1)return;u=!0,a=w.touches[0].clientX,d=w.touches[0].clientY;const y=document.getElementById("mobile-mirror-img");y&&(y.style.transition="none")},{passive:!0}),e.addEventListener("touchmove",w=>{if(!u||w.touches.length!==1)return;w.preventDefault();const y=w.touches[0].clientY-d,I=w.touches[0].clientX-a;if(Math.abs(y)>8&&Math.abs(y)>=Math.abs(I)){const E=document.getElementById("mobile-mirror-img");if(E){const $=Math.max(-68,Math.min(68,Math.round(y*.35)));E.style.transform=`translateY(${$}px)`}}},{passive:!1}),e.addEventListener("touchend",w=>{if(!u||!r)return;u=!1,g=Date.now();const y=document.getElementById("mobile-mirror-img"),I=w.changedTouches[0];if(!I){y&&(y.style.transition="transform 160ms ease",y.style.transform="");return}const E=I.clientX-a,$=I.clientY-d,q=k(I.clientX,I.clientY);if(!q){y&&(y.style.transition="transform 160ms ease",y.style.transform="");return}if(Math.abs($)>=20&&Math.abs($)>=Math.abs(E)){const ve=Math.round(-$*1.8);y&&(y.style.transition="transform 180ms ease",y.style.transform=""),P(r,"scroll",{rx:q.rx,ry:q.ry,deltaY:ve})}else y&&(y.style.transition="transform 120ms ease",y.style.transform=""),Math.hypot(E,$)<18&&(L(I.clientX,I.clientY),P(r,"tap",{rx:q.rx,ry:q.ry}))}),e.addEventListener("click",w=>{if(Date.now()-g<500||!r)return;const y=k(w.clientX,w.clientY);y&&(L(w.clientX,w.clientY),P(r,"tap",{rx:y.rx,ry:y.ry}))});let T=null,S=0;e.addEventListener("wheel",w=>{if(w.preventDefault(),!r)return;S+=w.deltaY;const y=k(w.clientX,w.clientY)||{rx:.5,ry:.5};T&&window.clearTimeout(T),T=window.setTimeout(()=>{const I=Math.round(S);S=0,r&&Math.abs(I)>=10&&P(r,"scroll",{rx:y.rx,ry:y.ry,deltaY:I})},120)},{passive:!1})}const t=document.getElementById("space-live-iframe");t&&B&&B.spaceHtml&&(t.srcdoc=kt(B)),document.getElementById("btn-space-snap-refresh")?.addEventListener("click",()=>{J("snapshot",{wantSnapshot:!0})}),document.getElementById("btn-space-scroll-up")?.addEventListener("click",()=>{J("scroll",{deltaY:-440,wantSnapshot:!0})}),document.getElementById("btn-space-scroll-down")?.addEventListener("click",()=>{J("scroll",{deltaY:440,wantSnapshot:!0})}),document.getElementById("space-mirror-stage")?.addEventListener("click",a=>{if(F)return;const d=a.currentTarget,u=document.getElementById("space-mirror-img");if(!d||!u)return;const g=u.getBoundingClientRect();if(g.width<20||g.height<20)return;const k=Math.max(0,Math.min(1,(a.clientX-g.left)/g.width)),L=Math.max(0,Math.min(1,(a.clientY-g.top)/g.height)),T=document.createElement("span");T.className="space-tap-dot",T.style.left=`${k*100}%`,T.style.top=`${L*100}%`,d.appendChild(T),window.setTimeout(()=>T.remove(),480),J("tap",{rx:k,ry:L,wantSnapshot:!0})}),document.getElementById("btn-space-open-chat")?.addEventListener("click",()=>{v="account_chat",U="",m(!0),r&&R(r,!0)}),document.getElementById("btn-spaces-focus-desktop")?.addEventListener("click",async()=>{if(!(!r||!h))try{await h.rpc("relay.navigateSection",{accountId:r,section:"focusDesktop"}),b("Switched to this account on the desktop")}catch(a){b(a instanceof Error?a.message:"Failed to switch to this account on the desktop")}}),document.querySelectorAll("[data-open-space-label]").forEach(a=>{a.addEventListener("click",()=>{oe(a.dataset.openSpaceHref||"",a.dataset.openSpaceLabel||"")})}),document.querySelectorAll("[data-space-action]").forEach(a=>{a.addEventListener("click",()=>{oe("",a.dataset.spaceAction||"")})}),document.getElementById("btn-set-refresh-quota")?.addEventListener("click",async()=>{b("Syncing all account quotas…",1400);try{await h?.rpc("relay.refreshQuota",{})}catch{}X="",await W(!1),m(!1)}),document.getElementById("btn-set-reload-web")?.addEventListener("click",async()=>{if(!(!r||!h)){b("Refreshing this account’s Muse web page…",1500);try{await h.rpc("relay.navigateSection",{accountId:r,section:"reload"}),b("Page refreshed")}catch(a){b(a instanceof Error?a.message:"Failed to refresh the page")}}}),document.getElementById("btn-set-open-muse-settings")?.addEventListener("click",()=>{r&&(b("Syncing this account's Muse web settings…",1500),ue(r,"settings",!1,{targetBucket:"settings"}))}),document.getElementById("btn-set-focus-desktop")?.addEventListener("click",async()=>{if(!(!r||!h))try{await h.rpc("relay.navigateSection",{accountId:r,section:"focusDesktop"}),b("Switched to this account on the desktop")}catch(a){b(a instanceof Error?a.message:"Failed to switch to this account on the desktop")}}),document.getElementById("btn-set-go-chat")?.addEventListener("click",()=>O("account_chat")),document.querySelectorAll("[data-open-settings-label]").forEach(a=>{a.addEventListener("click",async()=>{if(!r)return;const d=a.dataset.openSettingsHref||"",u=a.dataset.openSettingsLabel||"";b(`Syncing “${u}”…`,1400),await ue(r,"openItem",!1,{url:d,clickLabel:u,targetBucket:"settings"})})}),document.getElementById("switcher-backdrop")?.addEventListener("click",()=>{M=!1,m(!1)}),document.getElementById("btn-close-sheet")?.addEventListener("click",()=>{M=!1,m(!1)}),document.querySelectorAll("[data-switch-account]").forEach(a=>{a.addEventListener("click",()=>{const d=a.dataset.switchAccount;d&&Ce(d)})}),document.getElementById("btn-sw-refresh")?.addEventListener("click",async()=>{b("Syncing all account statuses…",1200);try{await h?.rpc("relay.refreshQuota",{})}catch{}X="",await W(!1),m(!1)}),document.getElementById("btn-sw-best")?.addEventListener("click",async()=>{if(h){M=!1,m(!1);try{const a=await h.rpc("relay.switchBest",{handoff:!1});a?.accountId&&(b(`Switched to the account with the most quota: ${a.alias||""}`),Ce(a.accountId))}catch(a){b(a instanceof Error?a.message:"Switch failed"),m(!1)}}}),document.getElementById("btn-sw-acc-settings")?.addEventListener("click",()=>O("account_settings")),document.getElementById("btn-sw-relay-conn")?.addEventListener("click",()=>O("relay_settings")),document.getElementById("btn-refresh-snapshot")?.addEventListener("click",async()=>{b("Syncing desktop status…",1200),X="",await W(!1),m(!1)}),document.querySelectorAll("[data-open-group]").forEach(a=>{a.addEventListener("click",()=>{const d=a.dataset.openGroup;d&&(_=d,v="group_chat",he="",m(!0),we(d,!1))})}),document.getElementById("btn-back-groups")?.addEventListener("click",()=>{_=null,v="groups",m(!1),W(!0)}),document.getElementById("btn-refresh-chat")?.addEventListener("click",()=>{r&&(U="",R(r,!1))}),document.getElementById("btn-refresh-group")?.addEventListener("click",()=>{_&&(he="",we(_,!1))}),document.getElementById("btn-new-chat")?.addEventListener("click",async()=>{if(!(!r||!h))try{await h.rpc("relay.newChat",{accountId:r}),H.delete(r),ye.delete(r),U="",b("New chat started"),m(!0),window.setTimeout(()=>r&&void R(r,!0),1200)}catch(a){b(a instanceof Error?a.message:"Failed to start a new chat")}}),document.getElementById("btn-handoff-chat")?.addEventListener("click",async()=>{if(!(!r||!h)){b("Extracting context and switching to the account with the most quota…");try{const a=await h.rpc("relay.switchBest",{currentAccountId:r,handoff:!0});a?.accountId&&(b(`Continued on ${a.alias||"the account with the most quota"}`),Ce(a.accountId))}catch(a){b(a instanceof Error?a.message:"Failed to continue on another account")}}}),document.getElementById("btn-approve-pending")?.addEventListener("click",()=>void xe("allow")),document.getElementById("btn-deny-pending")?.addEventListener("click",()=>void xe("deny")),document.getElementById("btn-stop-generation")?.addEventListener("click",()=>void at());const n=document.getElementById("chat-messages-scroll");n&&st(n),document.getElementById("btn-close-lightbox")?.addEventListener("click",()=>{V=null,m(!1)}),document.getElementById("img-lightbox")?.addEventListener("click",a=>{a.target===a.currentTarget&&(V=null,m(!1))}),document.getElementById("btn-pick-photo")?.addEventListener("click",()=>{document.getElementById("chat-photo-input")?.click()}),document.getElementById("chat-photo-input")?.addEventListener("change",async a=>{const d=a.target,u=Array.from(d.files||[]).slice(0,2);d.value="";for(const g of u){if(N.length>=2)break;const k=await gt(g);k&&N.push(k)}m(!1)}),document.querySelectorAll("[data-remove-photo]").forEach(a=>{a.addEventListener("click",()=>{const d=Number(a.dataset.removePhoto);Number.isInteger(d)&&d>=0&&d<N.length&&(N.splice(d,1),m(!1))})}),document.getElementById("btn-toggle-prompts")?.addEventListener("click",()=>{Q=!Q,m(!1)}),document.querySelectorAll("[data-quick-prompt]").forEach(a=>{a.addEventListener("click",()=>{const d=document.getElementById("chat-input");if(!d)return;d.value=a.dataset.quickPrompt||"",Y(d),Q=!1,m(!1);const u=document.getElementById("chat-input");u&&(u.value=a.dataset.quickPrompt||"",Y(u),u.focus())})}),document.querySelectorAll("[data-mention]").forEach(a=>{a.addEventListener("click",()=>{const d=document.getElementById("group-input");if(!d)return;const u=a.dataset.mention||"";d.value=d.value?`${d.value.trimEnd()} ${u}`:u,Y(d),d.focus()})});const s=document.getElementById("chat-input");s?.addEventListener("input",()=>Y(s));const i=document.getElementById("group-input");i?.addEventListener("input",()=>Y(i));const c=document.getElementById("app"),o=a=>{c?.classList.toggle("kb-open",a)};s?.addEventListener("focus",()=>o(!0)),s?.addEventListener("blur",()=>window.setTimeout(()=>o(!1),120)),i?.addEventListener("focus",()=>o(!0)),i?.addEventListener("blur",()=>window.setTimeout(()=>o(!1),120));const p=async()=>{const a=document.getElementById("chat-input");if(!a||!r||!h||K)return;const d=a.value.trim(),u=N.slice(0,2);if(!d&&u.length===0)return;const g=r;K=!0,a.value="",N=[],Y(a),ye.set(g,{text:d||"[图片]",atMs:Date.now()}),m(!0);const k=document.getElementById("btn-send-chat");k&&(k.disabled=!0);try{await h.rpc("relay.sendChat",u.length>0?{accountId:g,text:d,attachments:u}:{accountId:g,text:d},35e3),window.setTimeout(()=>r===g&&void R(g,!0),900)}catch(L){b(L instanceof Error?L.message:"Send failed")}finally{K=!1;const L=document.getElementById("btn-send-chat");L&&(L.disabled=!1)}};document.getElementById("btn-send-chat")?.addEventListener("click",()=>void p()),s?.addEventListener("keydown",a=>{a.key==="Enter"&&!a.shiftKey&&!a.isComposing&&(a.preventDefault(),p())});const f=async()=>{const a=document.getElementById("group-input");if(!a||!_||!h||K)return;const d=a.value.trim();if(!d)return;const u=_;K=!0,a.value="",Y(a);const g=document.getElementById("btn-send-group");g&&(g.disabled=!0);try{await h.rpc("relay.sendGroup",{groupId:u,text:d},35e3),await we(u,!0)}catch(k){b(k instanceof Error?k.message:"Failed to send group message")}finally{K=!1;const k=document.getElementById("btn-send-group");k&&(k.disabled=!1)}};document.getElementById("btn-send-group")?.addEventListener("click",()=>void f()),i?.addEventListener("keydown",a=>{a.key==="Enter"&&!a.shiftKey&&!a.isComposing&&(a.preventDefault(),f())}),document.getElementById("btn-copy-pair-url")?.addEventListener("click",async()=>{if(!h)return;const a=ct(h.config);try{await navigator.clipboard.writeText(a),b("Pairing link copied — open it directly in Safari")}catch{b("Copy the link from the browser address bar instead",2800)}}),document.getElementById("btn-reconnect")?.addEventListener("click",()=>{h&&(Re(h.config),b("Reconnecting…"))}),document.getElementById("btn-unpair")?.addEventListener("click",()=>{h?.destroy(),h=null,x=null,H.clear(),fe.clear(),Be.clear(),$e(),je.clear(),pe.clear(),r=null,_=null,M=!1,A=!1,N=[],V=null,dt(),b("Unpaired"),m(!1)})}window.addEventListener("message",e=>{const t=document.getElementById("space-live-iframe");if(!t||!t.contentWindow||e.source!==t.contentWindow)return;const n=e.data;!n||n.type!=="__muse_phone_space_act__"||!ke||n.nonce!==ke||v!=="spaces"||!B||F||J("clickAct",{actId:typeof n.actId=="string"?n.actId:"",label:typeof n.label=="string"?n.label:"",wantSnapshot:!1})});if("serviceWorker"in navigator&&window.location.protocol!=="file:"){let e=!1;navigator.serviceWorker.addEventListener("controllerchange",()=>{e||(e=!0,window.location.reload())}),window.addEventListener("load",()=>{navigator.serviceWorker.register("./sw.js",{updateViaCache:"none"}).then(t=>{t.update().catch(()=>{}),document.addEventListener("visibilitychange",()=>{document.hidden||t.update().catch(()=>{})})}).catch(()=>{})})}const Tt=ut(),ze=Tt||rt();ze?Re(ze):m(!1);

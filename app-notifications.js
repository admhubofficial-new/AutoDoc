(() => {
"use strict";
let dialog=null,pending=null,stack=null;
const node=(tag,cls,text)=>{const el=document.createElement(tag);if(cls)el.className=cls;if(text!==undefined)el.textContent=text;return el};
function build(){
 if(dialog)return;
 dialog=node("dialog","ui-confirm");dialog.id="appConfirmation";dialog.setAttribute("aria-labelledby","appConfirmationTitle");dialog.setAttribute("aria-describedby","appConfirmationMessage");
 const icon=node("div","ui-confirm-icon");icon.setAttribute("aria-hidden","true");
 const title=node("h2",null);title.id="appConfirmationTitle";
 const message=node("p",null);message.id="appConfirmationMessage";
 const actions=node("div","ui-confirm-actions");
 const cancel=node("button","ui-btn ui-confirm-cancel","Batal");cancel.type="button";cancel.autofocus=true;
 const accept=node("button","ui-btn ui-btn--primary ui-confirm-accept","Lanjutkan");accept.type="button";
 actions.append(cancel,accept);dialog.append(icon,title,message,actions);document.body.append(dialog);
 cancel.addEventListener("click",()=>finish(false));
 accept.addEventListener("click",()=>finish(true));
 dialog.addEventListener("cancel",event=>{event.preventDefault();finish(false)});
 dialog.addEventListener("keydown",event=>{if(event.key==="Escape"){event.preventDefault();event.stopPropagation();finish(false)}});
 dialog.addEventListener("close",()=>{if(!dialog.open&&pending)finish(false)});
}
function finish(accepted){
 if(!pending)return;
 const {resolve,origin}=pending;pending=null;
 if(dialog.open)dialog.close();
 if(origin?.isConnected&&!origin.disabled)origin.focus({preventScroll:true});
 resolve(accepted);
}
function confirm({title="Konfirmasi",message="",action="Lanjutkan",danger=false}={}){
 if(pending)return Promise.resolve(false);
 build();
 const origin=document.activeElement;
 dialog.dataset.tone=danger?"danger":"primary";
 dialog.querySelector(".ui-confirm-icon").textContent=danger?"!":"?";
 dialog.querySelector("#appConfirmationTitle").textContent=String(title);
 dialog.querySelector("#appConfirmationMessage").textContent=String(message);
 dialog.querySelector(".ui-confirm-accept").textContent=String(action);
 return new Promise(resolve=>{pending={resolve,origin};try{dialog.showModal();dialog.querySelector(".ui-confirm-cancel").focus({preventScroll:true})}catch(_){finish(false)}});
}
function toast(message,{tone="success"}={}){
 const text=String(message||"").trim();if(!text)return;
 if(!["success","error","warning","info"].includes(tone))tone="info";
 if(!stack){stack=node("div","ui-toast-stack");stack.setAttribute("aria-label","Notifikasi AutoDoc");document.body.append(stack)}
 if(Array.from(stack.children).some(n=>n.dataset.message===text&&n.dataset.tone===tone))return;
 const item=node("div","ui-toast ui-toast--"+tone);item.dataset.message=text;item.dataset.tone=tone;
 item.setAttribute("role",tone==="error"?"alert":"status");
 const icon=node("span","ui-toast-symbol",tone==="success"?"✓":tone==="error"?"!":tone==="warning"?"!":"i");icon.setAttribute("aria-hidden","true");
 const copy=node("div","ui-toast-copy");copy.append(node("strong",null,{success:"Berhasil",error:"Perlu perhatian",warning:"Perhatian",info:"Informasi"}[tone]),node("span",null,text));
 const close=node("button","ui-toast-close","×");close.type="button";close.setAttribute("aria-label","Tutup notifikasi");
 let timeout;
 const dismiss=()=>{clearTimeout(timeout);item.remove()};
 close.addEventListener("click",dismiss);
 item.append(icon,copy,close);stack.append(item);
 while(stack.children.length>3)stack.firstElementChild.remove();
 if(tone==="success"||tone==="info"){
  const schedule=()=>{clearTimeout(timeout);timeout=setTimeout(dismiss,5500)};
  item.addEventListener("mouseenter",()=>clearTimeout(timeout));item.addEventListener("mouseleave",schedule);
  item.addEventListener("focusin",()=>clearTimeout(timeout));item.addEventListener("focusout",schedule);schedule();
 }
}
function reset(){finish(false);stack?.replaceChildren()}
window.AutoDocNotifications=Object.freeze({confirm,toast,reset});
})();

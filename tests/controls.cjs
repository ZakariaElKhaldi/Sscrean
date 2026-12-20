const vm=require('vm'),fs=require('fs'),assert=require('node:assert/strict');
for (const path of process.argv.slice(2)) {
 const html=fs.readFileSync(path,'utf8');
 const elements={},sent=[],listeners={};
 for (const [,id] of html.matchAll(/ id="([\w-]+)"/g)) elements[id]={
   hidden:true,checked:true,addEventListener(n,f){this[n]=f},setAttribute(n,v){this[n]=v},getAttribute(n){return this[n]},
   dispatchEvent(e){this["on"+e.type]?.({target:this})},get valueAsNumber(){return Number(this.value)},classList:{remove(){}}};
 const c={performance,console,Blob,URL,addEventListener:(k,f)=>listeners[k]=f,document:{getElementById:id=>elements[id],addEventListener(){}},
   navigator:{},WebSocket:class{static OPEN=1},Event,KeyboardEvent:class{constructor(t,opts){Object.assign(this,opts)}},setInterval(){},fetch:async()=>{}};
 c.window=c;vm.createContext(c);
 for(const [,js] of html.matchAll(/<script>([\s\S]*?)<\/script>/g)) vm.runInContext(js,c);
 c.socket={readyState:1,send:x=>sent.push(JSON.parse(x).KeyboardEvent),addEventListener(){}};
 vm.runInContext('settings={webSocket:socket}',c);
 listeners.load();
 const click=id=>elements['draw-'+id].onclick();
 click("toggle");assert(!elements["draw-panel"].hidden);
 if(elements["show-sound"]){
  elements["show-sound"].onclick();
  assert(!elements["tools-sound"].hidden && elements["tools-draw"].hidden);
  assert.equal(typeof elements["usb-listen"].onclick, "function");
  assert.equal(typeof elements["usb-mic"].onclick, "function");
 }
 click("input");assert(!elements.enable_touch.checked && elements.enable_stylus.checked);
 click("input");assert(elements.enable_touch.checked);
 elements["show-video"].onclick();
 assert(elements["tools-draw"].hidden && !elements["tools-video"].hidden);
 for (const [control,input] of [["touch","enable_touch"],["stylus","enable_stylus"],["mouse","enable_mouse"],["fast","aggressive_seeking"]]) {
  const before=elements[input].checked;
  click(control);assert.equal(elements[input].checked,!before);
  click(control);assert.equal(elements[input].checked,before);
 }
 elements.energysaving.checked=false;
 click("video");assert(!elements.enable_video.checked);
 click("video");assert(elements.enable_video.checked);
 click("stats");assert.equal(elements["draw-toggle"].textContent,"Draw");
 click("fit");assert(!elements.stretch.checked);
 for(const value of [30,60,90,120]){
  elements["draw-rate"].onchange({target:{value}});
  assert.equal(elements["draw-rate"].value,String(value));
 }
 click("undo");click("redo");
 assert.equal(sent.map(k=>k.code).join(), "ControlLeft,KeyZ,KeyZ,ControlLeft,ControlLeft,ShiftLeft,KeyZ,KeyZ,ShiftLeft,ControlLeft");
 assert.equal(sent.at(-1).ctrl,false);assert.equal(sent.at(-1).shift,false);
 elements.video.pointerdown({pointerType:"pen",pressure:0.5,tiltX:20,tiltY:10,timeStamp:10});
 assert.match(elements["draw-pen"].textContent,/50%/);
 console.log(path,"passed");
}

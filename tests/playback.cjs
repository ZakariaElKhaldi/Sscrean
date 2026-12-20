// Replay identical MSE events against the shipped client and the generated page.
const vm = require("node:vm");
const fs = require("node:fs");
const assert = require("node:assert/strict");
const read = path => fs.readFileSync(path, "utf8");

function replay(code, patched) {
    let now = 0, time = 0, end = 1, seeks = [], appended = [], source, buffer, tick, frame;
    const ranges = {length:1, start:()=>0, end:()=>end};
    const video = {
        readyState:4, buffered:ranges, seekable:ranges,
        get currentTime(){return time}, set currentTime(value){time=value; seeks.push(time)},
        requestVideoFrameCallback(callback){frame=callback}
    };
    class MediaSource {
        constructor(){ source=this; this.readyState="open"; }
        static isTypeSupported(){return true}
        addEventListener(_, callback){this.open=()=>callback({target:this})}
        addSourceBuffer(){
            buffer={
                buffered:ranges, updating:false,
                addEventListener(_,cb){this.finish=()=>{this.updating=false;cb({target:this})}},
                appendBuffer(data){this.updating=true;appended.push(data)}
            };
            return buffer;
        }
    }
    const panel={};
    const c={window:{MediaSource},URL:{createObjectURL:()=>"blob:test",revokeObjectURL(){}},
        document:{getElementById:()=>panel,addEventListener(){}},setInterval:fn=>{tick=fn},
        performance:{now:()=>now},sock:{},video};
    vm.createContext(c);
    vm.runInContext(code,c);
    vm.runInContext("settings={frame_rate_input:{valueAsNumber:frame_rate_scale_inv(60)},check_aggressive_seek:{checked:true}};handle_messages(sock,video)",c);
    const send=data=>c.sock.onmessage({data});
    const start=()=>send('"NewVideo"');
    start();
    const first=new Uint8Array([1]);
    send(first);
    source.open();
    const opened=appended.length;
    if (patched) {
        assert.equal(opened,1);
        assert.equal(seeks.length,0);
        buffer.finish();
        assert.ok(time>0.98 && time<1);
    }
    for(let i=0;i<60;i++){
        now += 1000/60;
        time=end-0.016;
        send(new Uint8Array([2]));
        buffer.finish();
    }
    const seekCount=seeks.length;
    const stale=new Uint8Array([3]);
    send(new Uint8Array([4]));
    send(stale);
    const old=buffer;
    start();source.open();
    send(new Uint8Array([5]));
    old.finish();
    while(buffer.updating) buffer.finish();
    if(patched){
        assert(!appended.includes(stale));
        assert.equal(seekCount,1);
        now+=2000;
        frame(now,{mediaTime:0.96,presentedFrames:1});
        tick();
        assert.match(panel.textContent,/40 \/ 40 ms/);
    }else{
        assert.equal(opened,0);
        assert(appended.includes(stale));
        assert(seekCount>=60);
    }
    console.log(patched?"Updated":"Installed",{appendsAtOpen:opened,seeks:seekCount,staleData:appended.includes(stale)});
}
replay(read(process.argv[2]),false);
replay([...read(process.argv[3]).matchAll(/<script>([\s\S]*?)<\/script>/g)].find(m=>m[1].includes("function handle_messages"))[1],true);

const vm=require('node:vm'),fs=require('node:fs'),assert=require('node:assert/strict');
const packets=[];
let Processor;
class Base {constructor(){this.port={postMessage:p=>packets.push(p.slice())}}}
vm.runInNewContext(fs.readFileSync("web/audio-worklet.js","utf8"),{
  AudioWorkletProcessor:Base, registerProcessor:(_,p)=>Processor=p
});
const make=mic=>new Processor({processorOptions:{mic}});
const mic=make(true), play=make(false);
const silence=new Float32Array(128);
for(let i=0;i<4;i++) mic.process([[new Float32Array(128).fill(0.5)]],[[silence]]);
assert.equal(packets.length,1);
assert.equal(packets[0].length,480);
assert.equal(packets[0][0],16384);
assert(silence.every(x=>x===0));
const data=Int16Array.from({length:960},(_,i)=>i%2?-16384:8192);
for(let i=0;i<30;i++) play.port.onmessage({data});
assert(play.frames.length<=6);
const left=new Float32Array(128),right=new Float32Array(128);
play.process([],[[left,right]]);
assert(left.every(x=>x===0.25) && right.every(x=>x===-0.5));
console.log("Stereo PCM, mono mic, silent monitor and bounded playback passed");

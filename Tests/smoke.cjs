const fs=require('fs'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2]||'build/Studio.html','utf8');
let sr=44100,x=new Float32Array(sr*3);
const messages=[];
const elements={},empty=()=>{}, ctx=new Proxy({},{get:(t,p)=>empty});
class E{
 constructor(id){this.id=id;this.style={setProperty:empty};this.dataset={};this.textContent='';this.value='0';this.options=[];this.children=[];this.classList={add:empty,remove:empty,toggle:empty,contains:()=>false};}
 setAttribute(){} addEventListener(){} getContext(){return ctx} getBoundingClientRect(){return {width:1400,height:348}}
 append(...args){this.children.push(...args)} appendChild(n){this.append(n)} replaceChildren(){this.children=[]}
 closest(){return null} querySelector(){return null} querySelectorAll(){return []} remove(){}
 set innerHTML(t){init(t);this.html=t} get innerHTML(){return this.html||""} add(opt){this.options.push(opt)} click(){if(this.download){downloads.push([this.download,this.href]);}else this.onclick?.()}
}
function init(str){for(let [,id] of str.matchAll(/\bid="([^"]+)"/g)){assert(!elements[id],id);elements[id]=new E(id)}}
init(html.split('<script>')[0]);global.Option=E;
if(elements.rootPart)elements.rootPart.options=[new E,new E,new E];
global.document={getElementById:i=>elements[i],body:new E,documentElement:new E,querySelector:()=>null,querySelectorAll:()=>[],createElement:()=>new E};
const starts=[],param={setValueAtTime:empty,exponentialRampToValueAtTime:empty,linearRampToValueAtTime:empty};
const sound=()=>({start:(t,offset)=>{if(offset!=null){assert(t>=0);starts.push([t,offset])}},stop:empty,connect:empty,frequency:param,gain:param,Q:{}});
global.window={webkit:{messageHandlers:{rtd:{postMessage:m=>messages.push(m)}}},addEventListener:empty,AudioContext:class{
 sampleRate=sr;currentTime=1;createGain(){return sound()}createOscillator(){return sound()}createBiquadFilter(){return sound()}createBufferSource(){return sound()}createAnalyser(){return {connect:empty}}
 createBuffer(){return {getChannelData:()=>new Float32Array(sr)}}decodeAudioData(b,resolve){resolve({getChannelData:()=>x,sampleRate:sr,numberOfChannels:1,length:x.length})}
}};
URL.revokeObjectURL=empty;let downloads=[];global.requestAnimationFrame=empty;let db={};global.localStorage={getItem:k=>db[k],setItem:(k,v)=>db[k]=v,removeItem:empty};
const src=html.split('<script>')[1].split('</script>')[0].replace(/\}\)\(\);\s*$/,'globalThis.test={readKeyMap,keyAt,loadKeyFile,applyStyle16,buildMidiBytes,triggerDrumSynth,generatePattern,STYLE_NAMES,STYLE_PRESETS,estimateBpm,loadAudioFile,flushPendingUpdate,pattern:()=>pattern,state:()=>state,analysis:()=>analysis};})();');
Function(src)();
const r=window.RTD;
const pattern=test.pattern, state=test.state, flush=test.flushPendingUpdate;
const clock=(bpm=137.625,beat=0,num=4,den=4)=>{r.clock({bpm,beat,num,den});flush();};
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const last=k=>messages.filter(x=>x.kind===k).at(-1);
async function testNative(){
 assert(last('ready'));r.recall({revision:1,json:'{}'});clock();
 assert.equal(pattern().bpm,137.625);
 assert(elements.numBpm.disabled);
 for(const rate of [44100,48000]){
   sr=rate;x=new Float32Array(3*rate);
   for(let j=0;j<x.length;j++)x[j]=.5*Math.sin(2*Math.PI*110*j/sr)*Math.exp(-5*(j%Math.floor(sr*.5))/sr);
   await test.loadAudioFile({name:'guitar_70bpm.wav',arrayBuffer:()=>new ArrayBuffer(300)});
   assert(test.analysis().hasAudio);
   assert.equal(pattern().bpm,137.625);assert(pattern().bassNotes.length);
 }
 // Program change, running status, sysEx and key signatures in a conductor track.
 const tr=[0,255,89,2,253,0,0,192,1,0,144,36,64,0,36,0,0,240,2,1,247, 0x8f,0,255,89,2,2,1,0,255,47,0];
 const smf=Uint8Array.from([77,84,104,100,0,0,0,6,0,1,0,1,1,224,77,84,114,107,0,0,0,tr.length,...tr]);
 const keys=test.readKeyMap(smf);
 assert.deepEqual(keys,[{beat:0,root:3,scale:'major'},{beat:4,root:11,scale:'minor'}]);
 for(let i=0;i<smf.length;i++)assert.throws(()=>test.readKeyMap(smf.slice(0,i)));
 await test.loadKeyFile({arrayBuffer:()=>smf.buffer});flush();
 assert.equal(pattern().bassRootPc,3);clock(140,4,7,8);
 assert.deepEqual(pattern().meter,{num:7,den:8});assert.equal(pattern().bassRootPc,11);
 assert.equal(pattern().bassScaleName,'minor');clock(140,0);assert.equal(pattern().bassRootPc,3);
 const saved=last('state');r.recall({revision:2,json:saved.json});clock(140,4);
 assert.equal(pattern().bassRootPc,11);assert.equal(last('state').revision,2);
 for(const mode of ['hybrid','style','riff'])for(let i=0;i<20;i++)for(let m=0;m<5;m++){
   state().drumMode=mode;test.applyStyle16(i);flush();
   const [num,den]=[[4,4],[3,4],[6,8],[7,8],[5,4]][m];clock(140,4,num,den);
   const p=pattern();assert.deepEqual(p.meter,{num,den});assert.equal(p.bpm,140);
   for(const n of [...p.hits,...p.bassNotes])assert(n.timeSeconds>=0 && n.durationSeconds>0 && n.velocity>0 && n.velocity<=127);
   assert(test.buildMidiBytes(p,'both',true).length>90);
 }
 clock(20);assert.equal(pattern().bpm,20);clock(400);assert.equal(pattern().bpm,400);
 clock(140);test.applyStyle16(12);flush();
 await sleep(140);
 const drag=last('midi');assert.equal(drag.bpm,140);
 for (const kind of ['drums','bass']){
   const b=Buffer.from(drag[kind],'base64');
   assert.equal(b.toString('ascii',0,4),'MThd');assert.equal(b.readUInt16BE(8),1);
   assert.equal(b.readUInt16BE(10),2);assert.equal(b.readUInt16BE(12),960);
   const i=b.indexOf(Buffer.from([255,81,3]));assert(i>=0);
   assert.equal(b.readUIntBE(i+3,3),Math.round(6e7/140));
   assert.deepEqual([...b.slice(-3)],[255,47,0]);
 }
 elements.btnExportPack.click();await sleep(1);assert.equal(last('save').files.length,4);
 elements.syncTempo.onchange({target:{checked:false}});flush();
 elements.numBpm.onchange({target:{value:'82.5'}});flush();clock(170);assert.equal(pattern().bpm,82.5);
 elements.syncTempo.onchange({target:{checked:true}});flush();assert.equal(pattern().bpm,170);
 elements.keyMap.click();elements.keyRoot.onchange({target:{value:'8'}});flush();clock(140,0);
 assert.equal(pattern().bassRootPc,8);
 elements.keyMode.onchange({target:{value:'major'}});
 elements.scaleLock.onchange({target:{checked:true}});flush();
 assert(pattern().bassNotes.length && pattern().bassNotes.every(n=>[0,2,4,5,7,9,11].includes((n.midiNote+12-8)%12)));
 assert.equal(JSON.parse(last('state').json).scaleLock,true);
 sr=48000;x=new Float32Array(sr*181);
 for(let i=0;i<x.length;i++)x[i]=.4*Math.sin(2*Math.PI*110*i/sr)*Math.exp(-5*(i%24000)/sr);
 await test.loadAudioFile({name:'Limit.wav',arrayBuffer:()=>new ArrayBuffer(300)});
 assert.equal(test.analysis().durationSeconds,180);assert.equal(pattern().bpm,140);
 assert(pattern().hits.length && pattern().bassNotes.length);
 console.log('PASS: 181 s input truncated to 180 s at 48 kHz');
 console.log('PASS: 300 style/mode/meter cases, host BPM, key changes, recall, drag and export.');
}
testNative().catch(e=>{console.error(e);process.exitCode=1;});

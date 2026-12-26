// Lives inside the v1.16 scope. Only the AU injects a WebKit message handler.
const port=window.webkit?.messageHandlers?.rtd;
let scaleLock=false, auRevision=-1, syncTempo=true, syncMeter=true, projectKeys=[], followKeys=false;
let host={bpm:0,num:0,den:0,beat:0}, sendTimer, lastJSON='', lastPattern, lastOffset;
let suppressPublish=false, pendingFiles=[], loadingNative=null;
const send=(kind,data={})=>{if(port)port.postMessage({kind,revision:auRevision,...data});};
const validTempo=()=>host.bpm>=20&&host.bpm<=400;
const hostMeter=()=>METERS.findIndex(m=>m.num===host.num&&m.den===host.den);
const activeKey=()=>followKeys?keyAt(projectKeys,host.beat):null;
function applyProject(){
  if(!port)return;
  if(syncTempo&&validTempo()){state.tempoMode=1;state.manualBpm=host.bpm;}
  if(syncMeter&&hostMeter()>=0)state.meter=hostMeter();
  const k=activeKey();
  if(k){state.bassRoot=k.root;state.bassScale=k.scale;}
}
function projectInfo(){
  if(!port)return;
  const en=state.lang==='en';
  el('scaleLock').checked=scaleLock;
  el('syncTempo').checked=syncTempo;el('syncMeter').checked=syncMeter;
  const bpm=host.bpm ? (validTempo()?host.bpm+' BPM':'BPM '+host.bpm+' ⚠ 20–400') : (en?'Waiting · press Play':'Ожидание · нажми Play');
  el('hostTempo').textContent=bpm;
  el('hostMeter').textContent=host.num?host.num+'/'+host.den+(hostMeter()<0?' ⚠':''):'—';
  const k=activeKey();
  el('keyMap').textContent=projectKeys.length?'MIDI · '+projectKeys.length+(followKeys?' ✓':''):'MIDI Key';
  el('keyMap').classList.toggle('active',followKeys);
  el('keyMap').title=en?'Import SMF key signatures. Click again to disable.':'Загрузить тональность из MIDI. Повторный клик отключает карту.';
  el('hostKey').textContent=k?'MIDI Key':state.bassRoot<0?(en?'Riff':'Рифф'):(en?'Manual':'Вручную');
  el('keyRoot').value=String(state.bassRoot);el('keyMode').value=state.bassScale;
  for(const name of ['selTempoMode','rngBpm','numBpm','btnHalfBpm','btnDoubleBpm','btnTapTempo','useAudioTempo']){
    const node=el(name);if(node)node.disabled=syncTempo&&validTempo();
  }
  el('selMeter').disabled=syncMeter&&hostMeter()>=0;
  el('keyRoot').disabled=el('selBassRoot').disabled=!!k;
  el('keyMode').disabled=el('selBassScale').disabled=!!k;
  el('auNote').textContent=loadedRiff?loadedRiff.fileName+' · '+loadedRiff.duration.toFixed(1)+' s'+(loadedRiff.audioBuffer.duration>MAX_RIFF_SECONDS?' · max 180 s':''):
    (en?'Drop a guitar file · 180 s max':'Перетащи гитарный файл · до 180 с');
}
function bytes64(a){
  let s='';for(let i=0;i<a.length;i+=16384)s+=String.fromCharCode(...a.subarray(i,i+16384));
  return btoa(s);
}
function sendSave(name,bytes){
  pendingFiles.push({name,bytes:bytes64(bytes)});
  if(pendingFiles.length===1)queueMicrotask(()=>{send('save',{files:pendingFiles});pendingFiles=[];});
}
function persistAU(){
  if(!port||auRevision<0||suppressPublish)return;
  applyProject();
  const json=JSON.stringify({version:1,state,scaleLock,syncTempo,syncMeter,projectKeys,followKeys});
  if(json!==lastJSON){lastJSON=json;send('state',{json});}
}
function invalidateAU(){
  if(!port)return;
  clearTimeout(sendTimer);
  if(lastPattern){send('clear');lastPattern=null;}
}
function publishAU(){
  if(!port||auRevision<0||suppressPublish)return;
  projectInfo();persistAU();
  if(!pattern || (lastPattern===pattern&&lastOffset===state.keepWavStart))return;
  invalidateAU();
  sendTimer=setTimeout(()=>{
    if(!pattern||debounceT!==null)return;
    const midi=mode=>bytes64(buildMidiBytes(pattern,mode,state.keepWavStart,true));
    send('midi',{drums:pattern.hits.length?midi('drums'):'',bass:pattern.bassNotes.length?midi('bass'):'',bpm:pattern.bpm});
    lastPattern=pattern;lastOffset=state.keepWavStart;
  },65);
}
function receiveClock(next){
  const previousKey=activeKey();
  const before=[state.manualBpm,state.tempoMode,state.meter,state.bassRoot,state.bassScale];
  const old=host;host=next;
  if(previousKey&&!activeKey()){state.bassRoot=-1;state.bassScale="auto";}
  applyProject();
  const after=[state.manualBpm,state.tempoMode,state.meter,state.bassRoot,state.bassScale];
  if(before.some((n,i)=>n!==after[i])){
    syncUiFromState();scheduleUpdate(state.autoCooldown&&before[0]!==after[0]);
  }else if(old.bpm!==host.bpm||old.num!==host.num||old.den!==host.den||previousKey!==activeKey())projectInfo();
}
function recallAU(data){
  if(data.revision<auRevision)return;
  suppressPublish=true;invalidateAU();stopPlayback();clearTimeout(debounceT);debounceT=null;
  auRevision=data.revision;
  let cfg={};
  try{const parsed=JSON.parse(data.json);if(parsed?.version===1)cfg=parsed;}catch(_){}
  scaleLock=!!cfg.scaleLock;syncTempo=cfg.syncTempo!==false;syncMeter=cfg.syncMeter!==false;
  projectKeys=Array.isArray(cfg.projectKeys)?cfg.projectKeys.slice(0,4096).filter(k=>k&&Number.isFinite(k.beat)&&
    Number.isInteger(k.root)&&k.root>=0&&k.root<12&&['major','minor'].includes(k.scale)).sort((a,b)=>a.beat-b.beat):[];
  followKeys=!!cfg.followKeys&&!!projectKeys.length;
  state=loadSavedState(JSON.stringify(cfg.state||{}));
  if(!Number.isFinite(state.manualBpm))state.manualBpm=120;
  state.manualBpm=clamp(state.manualBpm,20,400);
  applyProject();
  abSlot=0;abSlots=[cloneState(state),cloneState(state)];undoStack.length=redoStack.length=0;
  suppressPublish=false;lastJSON='';
  if(loadedRiff)runAnalysis();
  generatePattern();syncUiFromState();updateStatus();drawWaveform();
}
async function loadKeyFile(f){
  if(!f)return;
  try{
    if(f.size>16*1024*1024)throw Error('MIDI > 16 MB');
    const keys=readKeyMap(new Uint8Array(await f.arrayBuffer()));
    projectKeys=keys;followKeys=true;
    if(!activeKey()){state.bassRoot=-1;state.bassScale='auto';}
    applyProject();syncUiFromState();scheduleUpdate(false);
  }catch(e){el('auNote').textContent=e.message;}
}
function wireAU(){
  if(!port)return;
  el('auStrip').hidden=false;
  for(const [id,orig] of [['keyRoot','selBassRoot'],['keyMode','selBassScale']]){
    el(id).innerHTML=el(orig).innerHTML;
    el(id).onchange=e=>{el(orig).value=e.target.value;el(orig).onchange(e);};
  }
  el('scaleLock').onchange=e=>{scaleLock=e.target.checked;scheduleUpdate(false);};
  el('syncTempo').onchange=e=>{syncTempo=e.target.checked;applyProject();syncUiFromState();scheduleUpdate(state.autoCooldown);};
  el('syncMeter').onchange=e=>{syncMeter=e.target.checked;applyProject();syncUiFromState();scheduleUpdate(false);};
  el('keyFile').onchange=e=>{loadKeyFile(e.target.files[0]);e.target.value='';};
  el('keyMap').onclick=()=>{
    if(!followKeys){el('keyFile').click();return;}
    followKeys=false;projectInfo();persistAU();
  };
  window.RTD={
    recall:recallAU,clock:receiveClock,stop:stopPlayback,
    error:msg=>{el('auNote').textContent=msg;},
    begin:meta=>{loadingNative={...meta,parts:[]};invalidateAU();el('auNote').textContent='… '+meta.name;},
    append:s=>{if(loadingNative)loadingNative.parts.push(Uint8Array.from(atob(s),c=>c.charCodeAt(0)));},
    finish:()=>{
      if(!loadingNative)return;
      const {parts,name}=loadingNative;loadingNative=null;
      const f=new File(parts,name);
      if(/\.midi?$/i.test(name)){publishAU();loadKeyFile(f);}else loadAudioFile(f);
    }
  };
  send('ready');
}

// SMF 0/1 -> project key events in quarter notes. No notes or tempo imported.
function readKeyMap(bytes) {
  function check(ok) { if (!ok) throw Error('Invalid MIDI / некорректный MIDI'); }
  check(bytes.length <= 16*1024*1024);
  const v = new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
  let p=0, end=bytes.length;
  const take=n=>{check(n>=0 && p+n<=end);p+=n;return p-n;};
  const u8=()=>v.getUint8(take(1)), u16=()=>v.getUint16(take(2)), u32=()=>v.getUint32(take(4));
  function vlq(){
    let x=0;
    for(let i=0;i<4;i++){const c=u8();x=x*128+(c&127);if(c<128)return x;}
    check(false);
  }
  check(u32()===0x4d546864);
  const len=u32();check(len>=6 && u16()<=1);
  const tracks=u16(), ppq=u16();check(tracks>0 && ppq>0 && ppq<32768);
  take(len-6);
  const keys=[];
  for(let i=0;i<tracks;i++){
    check(u32()===0x4d54726b);
    const size=u32();check(p+size<=end);end=p+size;
    let tick=0, running=0;
    while(p<end){
      tick+=vlq();let status=u8();
      if(status<128){check(running!==0);--p;status=running;}
      if(status<240){
        running=status;
        const count=(status&0xe0)===0xc0 ? 1:2;
        for(let j=0;j<count;j++)check(u8()<128);
      }else if(status===255){
        const id=u8(), n=vlq();
        if(id===0x59 && n===2){
          const fifths=v.getInt8(take(1)), minor=u8();
          check(Math.abs(fifths)<=7 && minor<=1 && keys.length<4096);
          keys.push({beat:tick/ppq,root:(84+7*fifths+9*minor)%12,scale:minor?'minor':'major'});
        }else take(n);
        if(id===47){check(n===0);p=end;}
      }else{
        check(status===240||status===247);running=0;take(vlq());
      }
    }
    end=bytes.length;
  }
  if(!keys.length)throw Error('MIDI без Key Signature (FF 59) · выберите тональность вручную');
  return keys.sort((a,b)=>a.beat-b.beat);
}
function keyAt(keys,beat) {
  let lo=0,hi=keys.length;
  while(lo<hi){const m=(lo+hi)>>1;if(keys[m].beat<=beat)lo=m+1;else hi=m;}
  return keys[lo-1] || null;
}

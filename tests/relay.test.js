const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const {EventEmitter}=require('node:events');
function fixture(networkInterfaces=()=>({})){
  let server,connection;
  class Server extends EventEmitter{constructor(options){super();server=this;this.options=options;}}
  class TikTok extends EventEmitter{
    constructor(id,options){super();this.id=id;this.options=options;connection=this;}
    connect(roomId){this.connectRoom=roomId;return Promise.resolve({roomId:'test-room'});}
    disconnect(){}
  }
  const text=fs.readFileSync(path.join(__dirname,'../chotlive-relay/relay.js'),'utf8');
  vm.runInNewContext(text,{process:{env:{}},console:{log(){},error(){}},require(name){
    if(name==='os')return {networkInterfaces};
    if(name==='ws')return {WebSocketServer:Server};
    if(name==='tiktok-live-connector')return {TikTokLiveConnection:TikTok};
    if(name==='./comment_normalizer')return require('../chotlive-relay/comment_normalizer');
    throw Error(name);
  }});
  const socket=new EventEmitter();socket.readyState=1;socket.sent=[];
  socket.send=raw=>socket.sent.push(JSON.parse(raw));
  let noDelay=false;server.emit('connection',socket,{socket:{setNoDelay(value){noDelay=value;}}});
  return {socket,server,get connection(){return connection;},get noDelay(){return noDelay;}};
}
test('relay forwards every chat immediately, including same msgId, and preserves Vietnamese',()=>{
  const f=fixture();
  f.socket.emit('message',Buffer.from(JSON.stringify({action:'connect',uniqueId:'@shop'})));
  assert.equal(f.connection.id,'shop');
  assert.equal(f.server.options.perMessageDeflate,false);
  assert.equal(f.noDelay,true);
  assert.equal(f.connection.options.processInitialData,false);
  const before=f.socket.sent.length;
  for(const text of ['Đỏ ắ ằ đ','Đỏ ắ ằ đ','Trắng']){
    f.connection.emit('chat',{msgId:'same',user:{uniqueId:'khach',nickname:'Nguyễn Ánh'},comment:text});
  }
  const messages=f.socket.sent.slice(before);
  assert.deepEqual(messages.map(m=>m.comment),['Đỏ ắ ằ đ','Đỏ ắ ằ đ','Trắng']);
  assert.ok(messages.every(m=>m.type==='chat' && m.nickname==='Nguyễn Ánh' && m.msg_id==='same'));
});
test('relay clock ping responds without waiting for TikTok',()=>{
  const f=fixture();f.socket.emit('message',Buffer.from('{"action":"ping","client_ts":123}'));
  const pong=f.socket.sent.find(m=>m.type==='pong');assert.equal(pong.type,'pong');assert.equal(pong.client_ts,123);
  assert.equal(typeof pong.server_ts,'number');
});
test('relay keeps listening when the host denies LAN interface enumeration',()=>{
  const f=fixture(()=>{throw Error('uv_interface_addresses denied');});
  assert.doesNotThrow(()=>f.server.emit('listening'));
  f.socket.emit('message',Buffer.from('{"action":"ping","client_ts":456}'));
  const pong=f.socket.sent.find(m=>m.type==='pong');
  assert.equal(pong.client_ts,456);
});

test('relay reuses the room id when rejoining the same LIVE and skips extra lookups',async()=>{
  const f=fixture();
  f.socket.emit('message',Buffer.from(JSON.stringify({action:'connect',uniqueId:'@shop'})));
  assert.equal(f.connection.options.fetchRoomInfoOnConnect,false);
  assert.equal(f.connection.connectRoom,undefined);
  await new Promise(r=>setImmediate(r));
  f.socket.emit('message',Buffer.from(JSON.stringify({action:'connect',uniqueId:'shop'})));
  await new Promise(r=>setImmediate(r));
  assert.equal(f.connection.connectRoom,'test-room');
});

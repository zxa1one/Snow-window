// 协议 2 回归测试：在演示主机上验证鉴权、只读、票据、切窗、拖拽释放和停止共享。
// 用法：node Tests/proto.cjs <演示主机工作目录>
const fs=require('fs'),assert=require('assert')
const dir=process.argv[2]
const wait=ms=>new Promise(r=>setTimeout(r,ms))
async function link(old){
  for(let i=0;i<100;i++){
    if(fs.existsSync(dir+'/link')){const u=fs.readFileSync(dir+'/link','utf8');if(u&&u!==old)return u}
    await wait(100)
  }
  throw Error('demo host not ready')
}
const events=()=>fs.existsSync(dir+'/events')?fs.readFileSync(dir+'/events','utf8').split('\n').filter(Boolean):[]
async function cmd(c,old){fs.writeFileSync(dir+'/cmd',c);return c==='stop'?null:link(old)}
function client(url){
  const [base,key]=url.split('#')
  return (path,body,token=key)=>fetch(base+path,{method:body?'POST':'GET',headers:{Authorization:'Bearer '+token},body:body&&JSON.stringify(body)})
}
async function main(){
  let url=await link(),api=client(url)
  // 错误令牌被拒
  assert.equal((await api('list',null,'wrong-token')).status,401)
  assert.equal((await api('frame',{id:'test'},'wrong-token')).status,401)
  const list=await (await api('list')).json()
  assert.equal(list.proto,2);assert.equal(list.control,true)
  // 票据链：每个操作返回一次性的下一张票据，旧票据重放被拒
  let {ticket}=await (await api('frame',{id:'test'})).json()
  let r=await (await api('action',{id:'test',ticket,action:'move',x:0.2,y:0.3})).json()
  assert(r.next)
  assert.equal((await api('action',{id:'test',ticket,action:'move',x:0.3,y:0.3})).status,409)
  // 拖拽：按下、移动、松开
  r=await (await api('action',{id:'test',ticket:r.next,action:'button',button:'left',down:true,x:0.2,y:0.3})).json()
  r=await (await api('action',{id:'test',ticket:r.next,action:'move',x:0.6,y:0.5})).json()
  r=await (await api('action',{id:'test',ticket:r.next,action:'button',button:'left',down:false,x:0.6,y:0.5})).json()
  // 双击、右键、滚动、按键、多行中文
  r=await (await api('action',{id:'test',ticket:r.next,action:'click',button:'left',count:2,x:0.5,y:0.5})).json()
  r=await (await api('action',{id:'test',ticket:r.next,action:'click',button:'right',count:1,x:0.5,y:0.5})).json()
  r=await (await api('action',{id:'test',ticket:r.next,action:'scroll',dx:0,dy:-120,x:0.5,y:0.5})).json()
  r=await (await api('action',{id:'test',ticket:r.next,action:'key',key:'enter',shift:true})).json()
  r=await (await api('action',{id:'test',ticket:r.next,action:'text',lines:true,text:'第一行中文\n第二行 🌏'})).json()
  assert(r.next)
  // 单行接口仍拒绝换行（旧网页行为不变）
  assert.equal((await api('action',{id:'test',ticket:r.next,action:'text',text:'a\nb'})).status,409)
  await wait(400)
  const ev=events()
  for(const want of ['move @0.20,0.30','button button=left down=1 @0.20,0.30','move @0.60,0.50','button button=left down=0','click button=left count=2','click button=right count=1','scroll @0.50,0.50','key key=enter shift=1','text lines=1 text=第一行中文\n第二行 🌏'.split('\n')[0]])
    assert(ev.some(e=>e.startsWith(want)),'missing event '+want+' in '+JSON.stringify(ev))
  console.log('PASS 错误令牌被拒、票据链与重放、拖拽/双击/右键/滚动/按键/多行中文')
  // 切换窗口后旧窗口票据失效
  ticket=(await (await api('frame',{id:'test'})).json()).ticket
  await api('frame',{id:'other'})
  assert.equal((await api('action',{id:'test',ticket,action:'tap',x:0.5,y:0.5})).status,409)
  console.log('PASS 切窗后旧操作失效')
  // 按住后输入停止，主机自动释放
  ticket=(await (await api('frame',{id:'test'})).json()).ticket
  await api('action',{id:'test',ticket,action:'button',button:'left',down:true,x:0.4,y:0.4})
  await wait(3600)
  assert(events().includes('release left'),'held button not released')
  console.log('PASS 按住后断线 2.5 秒内自动释放鼠标')
  // 只读共享不能操作
  url=await cmd('readonly',url);const ro=client(url)
  assert.equal((await api('list')).status,401,'old session should be revoked by restart')
  assert.equal((await (await ro('list')).json()).control,false)
  ticket=(await (await ro('frame',{id:'test'})).json()).ticket
  assert.equal((await ro('action',{id:'test',ticket,action:'tap',x:0.5,y:0.5})).status,403)
  console.log('PASS 重新共享后旧会话失效、只读时不能操作')
  // 停止共享后会话失效
  url=await cmd('control',url);api=client(url)
  assert.equal((await api('list')).status,200)
  await cmd('stop');await wait(400)
  const stopped=await api('list').then(r=>r.status,()=> 'offline')
  assert(stopped===401||stopped==='offline')
  console.log('PASS 停止共享后旧会话失效（'+stopped+'）')
  fs.writeFileSync(dir+'/cmd','quit')
}
main().catch(e=>{console.error(e.message);fs.writeFileSync(dir+'/cmd','quit');process.exit(1)})

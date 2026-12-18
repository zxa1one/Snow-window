'use strict'
const $=s=>document.querySelector(s)
let token=location.hash.slice(1)||sessionStorage.getItem('window-key')||localStorage.getItem('remembered')||''
if(location.hash&&localStorage.getItem('remembered')!==token)localStorage.removeItem('remembered')
$('#remember').checked=!!token&&localStorage.getItem('remembered')===token
$('#remember').onchange=()=>{if($('#remember').checked)localStorage.setItem('remembered',token);else localStorage.removeItem('remembered')}
$('#rate').onchange=()=>{clearTimeout(timer);if(!paused)refresh()}
if(location.hash){sessionStorage.setItem('window-key',token);history.replaceState(null,'','/')}
let current,canControl=false,paused=false,writing=false,ticket='',timer,scale=1,epoch=0,live=false
const state=(s,on=false)=>{$('#state').textContent=s;$('#state').classList.toggle('live',on)}
let notice
function warn(s){clearTimeout(notice);$('#hint').textContent=s;$('#hint').hidden=!s;if(s)notice=setTimeout(()=>warn(''),6000)}
function reset(clear=false){
  epoch++;clearTimeout(timer);live=false;ticket='';current=null
  if(clear){localStorage.removeItem('remembered');sessionStorage.removeItem('window-key');token=''}
  $('article').hidden=true;$('#offline').hidden=false;$('#shot').removeAttribute('src');$('#text').value=''
  state('未连接')
}
async function api(path,body){
  const controller=new AbortController(),timeout=setTimeout(()=>controller.abort(),10000)
  try{
    const r=await fetch('/'+path,{method:body?'POST':'GET',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:body?JSON.stringify(body):undefined,signal:controller.signal})
    if(r.status===401){reset(true);throw Error('本次共享已失效，请重新扫码')}
    const data=await r.json()
    if(!r.ok)throw Error(data.error||'暂时无法操作')
    return data
  }catch(e){if(e.name==='AbortError'||e instanceof TypeError)throw Error('连接中断，请检查 Mac 和手机的组网状态');throw e}
  finally{clearTimeout(timeout)}
}
function zoom(n){scale=Math.max(1,Math.min(4,n));$('#zoom').textContent=scale*100+'%';$('#shot').style.width=scale*100+'%'}
function choose(item,button){
  clearTimeout(timer);epoch++;ticket='';current=item;paused=false;$('#pause').textContent='暂停'
  $('#shot').removeAttribute('src');$('#text').value='';zoom(1);warn('')
  document.querySelectorAll('.tabs button').forEach(b=>b.classList.toggle('on',b===button))
  $('#raise').hidden=!canControl||item.desktop;$('#title').textContent=item.title
  $('#mode').textContent=canControl?'轻点操作 · 放大后可拖动画面':'只读模式';$('#time').textContent=''
  refresh()
}
async function connect(){
  if(!token){reset();warn('请用手机相机扫描新的连接码');return}
  state('正在连接');warn('')
  try{
    const data=await api('list');live=true;canControl=data.control
    $('#offline').hidden=true;$('article').hidden=false;$('#controls').hidden=!canControl
    $('#tabs').replaceChildren()
    data.items.forEach((item,i)=>{
      const b=document.createElement('button');b.textContent=item.app;b.onclick=()=>choose(item,b)
      $('#tabs').appendChild(b);if(i===0)choose(item,b)
    })
  }catch(e){reset();warn(e.message)}
}
async function refresh(){
  if(!live||!current||document.hidden)return
  clearTimeout(timer)
  const seq=++epoch;let delay=Number($('#rate').value)
  try{
    const data=await api('frame',{id:current.id})
    if(seq!==epoch)return
    const src='data:image/jpeg;base64,'+data.frame
    const img=new Image();img.src=src;await img.decode()
    if(seq!==epoch)return
    $('#shot').src=src;ticket=data.ticket;state(paused?'已暂停':'已连接',true)
    $('#time').textContent=new Date().toTimeString().slice(0,8)+' 更新'
  }catch(e){
    if(seq!==epoch)return
    ticket='';delay=3500;state('画面中断');warn(e.message)
  }finally{if(seq===epoch&&live&&!paused&&!document.hidden&&Number($('#rate').value)>0)timer=setTimeout(refresh,delay)}
}
async function action(name,extra={}){
  if(!live||!canControl||writing)return
  if(!ticket){warn('等待新画面后再试');return}
  const seq=++epoch;clearTimeout(timer);writing=true
  const args={action:name,id:current.id,ticket,x:0.5,y:0.5,...extra};ticket=''
  try{
    await api('action',args)
    if(seq===epoch){warn('');if(name==='text'&&$('#text').value===args.text)$('#text').value=''}
  }catch(e){warn(e.message)}
  finally{writing=false;if(seq===epoch)timer=setTimeout(refresh,280)}
}
$('#shot').onclick=e=>{
  const box=e.currentTarget.getBoundingClientRect()
  action('tap',{x:(e.clientX-box.left)/box.width,y:(e.clientY-box.top)/box.height})
}
$('#write').onclick=()=>{if($('#text').value)action('text',{text:$('#text').value})}
document.querySelectorAll('[data-action]').forEach(b=>b.onclick=()=>action(b.dataset.action))
$('#raise').onclick=()=>action('raise')
$('#plus').onclick=()=>zoom(scale+.5)
$('#minus').onclick=()=>zoom(scale-.5)
$('#pause').onclick=()=>{paused=!paused;clearTimeout(timer);$('#pause').textContent=paused?'继续':'暂停';if(!paused)refresh();else state('已暂停')}
$('#fresh').onclick=refresh;$('#retry').onclick=connect
$('#exit').onclick=()=>{reset(true);warn('本机已断开。停止所有访问请在 Mac 端停止共享。')}
document.addEventListener('visibilitychange',()=>{if(document.hidden){clearTimeout(timer);ticket='';epoch++}else if(live)refresh()})
connect()

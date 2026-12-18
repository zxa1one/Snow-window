const fs=require('fs'),assert=require('assert'),{chromium}=require('playwright-core')
const tmp=process.argv[2]
const wait=ms=>new Promise(r=>setTimeout(r,ms))
async function link(n){
 for(let i=0;i<90;i++){if(fs.existsSync(tmp+'/link'+n))return fs.readFileSync(tmp+'/link'+n,'utf8');await wait(100)}
 throw Error('no listener')
}
async function smoke(){
 const url=await link(1),[base,key]=url.split('#')
 const api=(path,body)=>fetch(base+path,{method:body?'POST':'GET',headers:{Authorization:'Bearer '+key},body:body&&JSON.stringify(body)})
 assert.equal((await fetch(base+'list')).status,401)
 assert.equal((await api('frame',{id:'bad'})).status,403)
 const {ticket}=await (await api('frame',{id:'test'})).json()
 const tap={id:'test',ticket,action:'tap',x:0.5,y:0.5}
 assert.equal((await api('action',tap)).status,200)
 assert.equal((await api('action',tap)).status,409)
 console.log('PASS local pairing, selection, replay checks')
 const browser=await chromium.launch({channel:'chrome',headless:true})
 try{
 for(const width of [390,360]){
 const ctx=await browser.newContext({viewport:{width,height:810},hasTouch:true,isMobile:true})
 const p=await ctx.newPage()
 p.on('pageerror',e=>console.error(e.message))
 p.setDefaultTimeout(5500)
 await p.goto(url)
 await p.waitForSelector('#state.live')
 assert.equal(p.url(),base)
 assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
 await p.screenshot({path:process.env.PREVIEW+'/mobile'+width+'.png'})
 await p.check('#remember')
 const q=await p.context().newPage()
 await q.goto(base)
 await q.waitForSelector('#state.live',{timeout:5500})
 await q.close()
 await p.selectOption('#rate','0')
 await p.waitForTimeout(450)
 await p.click('#pause')
 await p.click('#plus')
 await p.fill('#text','继续测试中文')
 await p.click('#write')
 await p.waitForFunction(()=>!document.querySelector('#text').value)
 await p.waitForTimeout(600)
 await p.click('#tabs button:nth-child(2)')
 await p.waitForFunction(()=>document.querySelector('#title').textContent==='切换窗口练习'&&document.querySelector('img').naturalWidth>0)
 await p.click('#exit')
 assert(await p.locator('#offline').isVisible())
 assert.equal(await p.evaluate(()=>localStorage.getItem('remembered')),null)
 await p.close()
 console.log('PASS mobile '+width+'px')
 }
 } finally {await browser.close()}
 fs.unlinkSync(tmp+'/link1')
 const next=await link(2)
 assert.notEqual(next,url)
 assert.equal((await api('list')).status,401)
 fs.unlinkSync(tmp+'/link2')
 console.log('PASS restart revokes old session')
}
smoke().catch(e=>{console.error(e.message.split('http:')[0]);process.exit(1)})

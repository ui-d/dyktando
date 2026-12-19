
'use strict'
// Keep the three ribbons on separate layers. Their artwork is static, so
// changes to playback and scroll position never require canvas redraws.
const $ = selector => document.querySelector(selector)
const all = selector => [...document.querySelectorAll(selector)]
const reduced = matchMedia('(prefers-reduced-motion: reduce)')
const stage = $('#demo')
const ribbons = all('.ocean canvas')
const hero = $('.hero')
const dock = $('.apps')
const record = $('#record')
const play = $('#play')
const msg = $('#message')
const note = $('.hint')
const motion = 'cubic-bezier(.22,.75,.22,1)'

function paintRibbons(){
  const w = 1660, h = 424, d = Math.min(devicePixelRatio,1.8)
  ribbons.forEach((canvas,j)=>{
    canvas.width = Math.round(w*d)
    canvas.height = Math.round(h*d)
    const ctx = canvas.getContext('2d')
    ctx.scale(d,d)
    ctx.lineWidth=.92
    ctx.strokeStyle=['#2359f4','#5081fc','#6fa9ff'][j]
    for(let i=0;i<52;i++){
      const u=i/51
      ctx.globalAlpha=(.16+.63*u)*(1-.24*j)
      ctx.beginPath()
      for(let x=0;x<=w;x+=5){
        const t=x/w,a=t*12.5+j*.75,amp=h*(.151+.102*Math.cos(2*Math.PI*t))
        const y=h*.5+amp*((.4+.68*u)*Math.sin(a+u*1.6-.9)+.32*Math.sin(a*1.93-u*2+j)+.21*Math.cos(29*t+u*2))+(j-1)*21
        ctx.lineTo(x,y)
      }
      ctx.stroke()
    }
  })
}
paintRibbons()
if('IntersectionObserver' in window){
  const observer = new IntersectionObserver(([entry])=>{
    hero.classList.toggle('away',!entry.isIntersecting)
  })
  observer.observe(hero)
}
const meter = [6,11,17,9,20,28,16,8,14,23,31,20,13,7,10,26,18,8,14,7,5]
$('.bars').innerHTML = meter.map((h,i)=>
  '<i style="height:'+h+'px;--tempo:'+(615+((i*137)%375))+'ms;--lag:-'+((i*151)%600)+'ms"></i>'
).join('')

const icon = name => '<svg aria-hidden="true"><use href="#i-'+name+'"/></svg>'
const enabled = el => el.getAttribute('aria-checked') === 'true'
function choose(list,k) {
  list.forEach((v,i) => v.setAttribute('aria-pressed',String(i===k)))
}
function elem(tag, text, cls) {
  const node=document.createElement(tag)
  if (text !== undefined) node.textContent=text
  if (cls) node.className=cls
  return node
}
const apps = all('.app')
const names = apps.map(x=>x.textContent.trim())
const logos = apps.map(x=>x.querySelector('svg'))
const appLogo = app => logos[names.indexOf(app)].cloneNode(true)
const samples = [
  ['Slack','Channel','#design','The prototype is ready. Could everyone leave feedback in the thread before lunch?'],
  ['New Message','To','Alex Morgan',$('#message').textContent],
  ['Notion','Page','Project notes','Next steps for the launch. Review the pricing page, test signup and schedule the announcement.'],
  ['Messages','To','Sam','I’m grabbing a coffee on my way over. Would you like anything?'],
  ['Claude','Chat','New prompt','Review this pull request for edge cases and suggest a regression test for each one.']
]
const mail = [
  'Hey Alex, the new designs look great. Let’s share them with the team on Friday.',
  'Hey Alex, I just sent the release notes. Could you check the last paragraph?',
  samples[1][3]
]
const phrases = [
  [0,'Um, so let’s ship on Friday, like, after lunch.','Let’s ship on Friday after lunch.',['Um, so ', 'like, ']],
  [1,'Hey Alex, um, could we move our meeting to, uh, Thursday?','Hey Alex, could we move our meeting to Thursday?',['um, ', ', uh, ']],
  [4,'Could you, you know, check the login flow and, um, write a test?','Could you check the login flow and write a test?',[', you know,', ', um,']]
]
const terms = [
  ['Next.js','We built our website with ','.'],
  ['PostHog','Check the signup funnel in ',' before the launch.'],
  ['Dyktando','I dictated this note with ','.']
]
let chosen=1, mailIndex=0, visible=[], activeApp='All apps'
const archive = [
  ['Mail','Today','11:42','Can we move the design review to Friday morning?'],
  ['Slack','Today','10:15','The launch is on Friday. Let’s send the notes to the team on Thursday.'],
  ['Notion','Today','09:08','Bring the latest signup numbers to the product review.'],
  ['Claude','Yesterday','16:42','Check why the login session ends after redirect and write a test that fails first.'],
  ['Messages','Yesterday','14:11','I’ll meet you by the station after lunch.'],
  ['Slack','Yesterday','09:16','Can you share the latest launch checklist?']
].map(([app,date,time,text])=>({app,date,time,text}))
const formatTime = () => new Date().toLocaleTimeString('en-GB',{hour:'2-digit',minute:'2-digit'})

function saveDemo(app,text) {
  if (enabled($('#off'))) return false
  archive.unshift({app,date:'Today',time:formatTime(),text})
  renderHistory()
  renderDaily()
  renderAnswer()
  return true
}
// The dock uses equal-width columns, so moving the selection needs no layout reads.
function selectApp(i){
  chosen=i
  choose(apps,i)
  dock.style.setProperty('--at',i)
}
function updateAppHeader(i){
  const [title,label,to]=samples[i]
  $('#appName').replaceChildren(appLogo(names[i]),document.createTextNode(title))
  $('.field').replaceChildren(document.createTextNode(label+': '),elem('span',to))
}
function fadeIn(el,duration=230){
  if (reduced.matches) return
  el.animate([{opacity:0,transform:'translateY(3px)'},{opacity:1,transform:'translateY(0)'}],{duration,easing:motion})
}
function setNote(text,link){
  note.replaceChildren(document.createTextNode(text))
  if(link)note.append(link)
  fadeIn(note)
}
function setMode(mode){
  stage.classList.toggle('playing',mode==='playing')
  stage.classList.toggle('paused',mode==='paused')
  play.dataset.mode=mode
  const pause=mode==='playing'
  const resume=mode==='paused'
  $('#playLabel').textContent=pause?'Pause demo':resume?'Resume demo':'Play again'
  record.setAttribute('aria-label',pause?'Pause sample dictation':resume?'Resume sample dictation':'Play sample dictation')
  record.title=record.getAttribute('aria-label')
  $('#copyMessage').disabled=pause||resume
}
let currentRun=null
function complete(run){
  if(currentRun!==run)return
  currentRun=null
  if(reduced.matches)msg.textContent=run.text
  msg.removeAttribute('aria-busy')
  setMode('idle')
  const saved=run.canSave && saveDemo(names[run.app],run.text)
  const jump=elem('a',saved?'Find in history':'Off the Record')
  jump.href=saved?'#history':'#privacy'
  if(saved)jump.onclick=()=>resetFilters()
  setNote('Pasted into '+names[run.app]+' · ',jump)
}
function reveal(run){
  if(currentRun!==run)return
  if(run.app!==displayed){
    displayed=run.app
    updateAppHeader(run.app)
    fadeIn($('#appName'))
    fadeIn($('.field'))
  }
  if(reduced.matches){
    complete(run)
    return
  }
  // Lay out all words in one pass. Animate opacity and transform only.
  run.revealing=true
  const fragment=document.createDocumentFragment()
  const tokens=run.text.split(/(\s+)/u)
  const spans=[]
  tokens.forEach((part,i)=>{
    if(i%2)fragment.append(part)
    else{
      const word=elem('span',part,'spoken')
      fragment.append(word)
      spans.push(word)
    }
  })
  msg.replaceChildren(fragment)
  let delay=15
  run.frames=spans.map((word,i)=>{
    const anim=word.animate(
      [{opacity:0,transform:'translateY(3px)'},{opacity:1,transform:'translateY(0)'}],
      {duration:255,delay,fill:'backwards',easing:'cubic-bezier(.2,.62,.27,1)'}
    )
    delay+=Math.min(178,64+word.textContent.length*10)+(/[.,?!]$/.test(word.textContent)?100:0)
    return anim
  })
  run.frames.at(-1).onfinish=()=>complete(run)
}
let displayed=1
function runDemo(i,prepared,fromOutside=false){
  // Keep the outgoing sample at its current opacity. Canceling a word
  // with a pending delay would expose the rest of the line for one frame.
  const switchingDuringExit=currentRun && !currentRun.revealing
  if(currentRun){
    for(const animation of currentRun.frames){
      animation.onfinish=null
      if(animation.playState!=='finished')animation.pause()
    }
    if(!currentRun.revealing){
      currentRun.frames.forEach(a=>a.cancel())
    }
  }
  const text=prepared ?? (i===1?mail[mailIndex++%mail.length]:samples[i][3])
  const run={app:i,text,canSave:!enabled($('#off')),frames:[],paused:false}
  currentRun=run
  selectApp(i)
  // Never move the viewport on an app switch. If the demo is below the
  // fold, scroll just far enough to reveal its controls.
  const rect=stage.getBoundingClientRect()
  const needsScroll=fromOutside || rect.bottom>innerHeight+8 || rect.top<60
  if(needsScroll){
    stage.scrollIntoView({block:fromOutside?'center':'nearest',behavior:reduced.matches?'instant':'smooth'})
  }
  msg.setAttribute('aria-busy','true')
  setMode('playing')
  setNote('Playing sample · No microphone needed')
  if(reduced.matches||switchingDuringExit){reveal(run);return}
  const out=msg.animate(
    [{opacity:1,transform:'translateY(0)'},{opacity:0,transform:'translateY(-3px)'}],
    {duration:155,delay:fromOutside?425:0,fill:'forwards',easing:'ease-in'}
  )
  run.frames=[out]
  out.onfinish=()=>{
    out.cancel()
    if(currentRun===run)reveal(run)
  }
}
function toggleDemo(){
  if(!currentRun){runDemo(chosen);return}
  currentRun.paused=!currentRun.paused
  const paused=currentRun.paused
  for(const a of currentRun.frames){
    if(a.playState!=='finished') paused?a.pause():a.play()
  }
  setMode(paused?'paused':'playing')
  setNote(paused?'Demo paused · Resume when ready':'Playing sample · No microphone needed')
}
selectApp(1)
updateAppHeader(1)
apps.forEach((app,i)=>app.onclick=()=>runDemo(i))
play.onclick=record.onclick=toggleDemo
$('#add').onclick=e=>{e.preventDefault();runDemo(chosen,undefined,true)}
reduced.addEventListener('change',()=>{
  if(!reduced.matches||!currentRun)return
  currentRun.frames.forEach(a=>a.cancel())
  reveal(currentRun)
})

// Walkthrough
const steps=all('#how .steps button')
let phase=0, walkthroughTimer
$('.sound').innerHTML=Array.from({length:31},(_,i)=>'<i style="height:'+(20+Math.abs(Math.sin(i*.68))*140*Math.sin(i/30*Math.PI))+'px;animation-delay:-'+i*.16+'s"></i>').join('')
function goToStep(i) {
  clearTimeout(walkthroughTimer)
  phase=i
  choose(steps,i)
  all('.scene>*').forEach((el,k)=>el.hidden=k!==i)
  $('#phase').textContent=['Click the key to play','Listening on your Mac','Inserted into Notes'][i]
  $('#advance').textContent=i===2?'Start again':'Show next step'
}
steps.forEach((v,i)=>v.onclick=()=>goToStep(i))
$('#advance').onclick=()=>goToStep((phase+1)%3)
$('.keycap').onclick=()=>{
  goToStep(1)
  walkthroughTimer=setTimeout(()=>goToStep(2),2100)
}

// Compare prepared transcripts and preview a dictionary entry
function updatePhrase() {
  const [i,raw,result,fillers]=phrases[$('#phrase').selectedIndex]
  const clean=enabled($('#clean'))
  const target=$('#raw')
  target.replaceChildren()
  let pos=0
  for(const token of fillers){
    const idx=raw.indexOf(token,pos)
    target.append(raw.slice(pos,idx),elem(clean?'del':'span',token))
    pos=idx+token.length
  }
  target.append(raw.slice(pos))
  $('#cleanLabel').textContent=clean?'With cleanup':'Original transcript'
  $('#output').textContent=clean?result:raw
  $('#post').innerHTML=icon('pen')+' Try in '+names[i]
}
function updateWord(reset=false){
  const [term,begin,end]=terms[$('#spelling').selectedIndex]
  if(reset) $('#customWord').value=term
  const word=$('#customWord').value.trim() || $('#spelling').value
  $('#wordOutput').replaceChildren(document.createTextNode(begin),elem('mark',word),document.createTextNode(end))
}
$('#phrase').onchange=updatePhrase
$('#post').onclick=()=>runDemo(phrases[$('#phrase').selectedIndex][0],$('#output').textContent,true)
$('#resetWord').onclick=$('#spelling').onchange=()=>updateWord(true)
$('#customWord').oninput=()=>updateWord()
$('#postWord').onclick=()=>runDemo(2,$('#wordOutput').textContent,true)
updateWord(true)
updatePhrase()

// Search, copy and export the same records shown in the demo
const search=$('#search'),dateFilter=$('#dateFilter'),appFilter=$('#appFilter')
const side=[$('#everything')]
names.forEach((name,i)=>{
  const b=elem('button')
  b.append(appLogo(name),name)
  $('#channels').append(b)
  side.push(b)
  appFilter.add(new Option(name,name))
})
function setApp(name){
  activeApp=name
  appFilter.value=name
  choose(side,names.indexOf(name)+1)
  renderHistory()
}
side.forEach((b,i)=>b.onclick=()=>setApp(i?names[i-1]:'All apps'))
function resetFilters(phrase=''){
  search.value=phrase
  dateFilter.selectedIndex=0
  setApp('All apps')
}
function highlight(node,text,q){
  let start=0,idx
  const lower=text.toLowerCase()
  while(q && (idx=lower.indexOf(q,start))>=0){
    node.append(text.slice(start,idx),elem('mark',text.slice(idx,idx+q.length)))
    start=idx+q.length
  }
  node.append(text.slice(start))
}
function renderHistory(){
  const q=search.value.trim().toLowerCase()
  const day=dateFilter.value
  visible=archive.filter(r=>(activeApp==='All apps'||r.app===activeApp)
    &&(day==='All dates'||r.date===day)
    &&[r.text,r.date,r.app,r.time].join(' ').toLowerCase().includes(q))
  const list=$('#results')
  list.replaceChildren()
  list.scrollTop=0
  for(const r of visible){
    const entry=elem('div',undefined,'entry'),body=elem('div'),p=elem('p')
    highlight(p,r.text,q)
    body.append(elem('b',r.app),elem('small',r.date+' · '+r.time),p)
    const b=elem('button',undefined,'copyRow')
    b.innerHTML=icon('copy')
    b.title='Copy dictation'
    b.setAttribute('aria-label','Copy '+r.app+' dictation from '+r.date+' '+r.time)
    b.onclick=()=>copyText(b,p,true)
    entry.append(appLogo(r.app),body,b)
    list.append(entry)
  }
  if(!visible.length){
    const empty=elem('div',undefined,'empty'),reset=elem('button','Show all dictations','inline')
    reset.onclick=()=>resetFilters()
    empty.append(elem('b','No matching dictations'),elem('p','Try another phrase or broaden your filters.'),reset)
    list.append(empty)
  }
  $('#matches').textContent=visible.length+' of '+archive.length+' dictations'
  $('#export').disabled=!visible.length
}
search.oninput=dateFilter.onchange=renderHistory
appFilter.onchange=()=>setApp(appFilter.value)
$('#clear').onclick=()=>resetFilters()
all('.practice button').forEach(b=>b.onclick=()=>{
  resetFilters(b.textContent)
  $('.archive').scrollIntoView({block:'center'})
})
async function copyText(button,source,iconOnly=false){
  if(button.dataset.busy)return
  button.dataset.busy='yes'
  const original=button.innerHTML
  try{
    await navigator.clipboard.writeText(source.textContent)
    button.innerHTML=iconOnly?icon('check'):'Copied'
  }catch{
    const range=document.createRange()
    range.selectNodeContents(source)
    getSelection().removeAllRanges()
    getSelection().addRange(range)
    button.textContent=iconOnly?'⌘C':'Selected · Press ⌘C'
  }
  setTimeout(()=>{button.innerHTML=original;delete button.dataset.busy},1900)
}
$('#copyMessage').onclick=()=>copyText($('#copyMessage'),$('#message'),true)
$('#copy').onclick=()=>copyText($('#copy'),$('.terminal pre'))
$('#mcp').onclick=()=>copyText($('#mcp'),$('#agent pre'))
function downloadMarkdown(rows,title){
  const escape=s=>s.replace(/[\\`*_{}\[\]<>#]/g,c=>'\\'+c)
  const md='# '+title+'\n\n'+rows.map(r=>'## '+r.date+' · '+r.time+' · '+r.app+'\n\n'+escape(r.text)).join('\n\n')+'\n'
  const url=URL.createObjectURL(new Blob([md],{type:'text/markdown;charset=utf-8'}))
  const a=elem('a')
  a.href=url
  a.download=title+'.md'
  document.body.append(a)
  a.click()
  a.remove()
  setTimeout(()=>URL.revokeObjectURL(url),2000)
}
const today=()=>archive.filter(r=>r.date==='Today')
$('#export').onclick=()=>downloadMarkdown(visible,'Dyktando sample history')
$('#downloadToday').onclick=()=>downloadMarkdown(today(),'Today')
function renderDaily(){
  const list=$('#daily')
  list.replaceChildren()
  for(const r of today())list.append(elem('small',r.time+' · '+r.app),elem('p',r.text))
  list.scrollTop=0
}
function renderAnswer(){
  const i=$('#query').selectedIndex
  const answer=$('#answer')
  const access=enabled($('#access'))
  answer.replaceChildren()
  if(!access){
    answer.append(elem('small','Agent access is off'),'Allow this preview to search the sample history. No request goes to Claude.')
  }else{
    const results=archive.filter(r=>i===2||r.text.toLowerCase().includes(['login','launch'][i]))
    const hit=results[0]
    answer.append(elem('small','Sample result · '+hit.app+' · '+hit.date+' '+hit.time),'“'+hit.text+'”')
  }
  $('#agentEnable').textContent=access?'Disable sample access':'Enable sample access'
}
const flows=all('.workflow button')
flows.forEach((b,i)=>b.onclick=()=>{
  choose(flows,i)
  $('#notes').hidden=!!i
  $('#agent').hidden=!i
})
$('#query').onchange=renderAnswer
$('#agentEnable').onclick=()=>$('#access').click()
renderHistory()
renderDaily()
renderAnswer()

// Privacy simulator shares settings with the demos above
function updatePrivacy(){
  const off=enabled($('#off')),clean=enabled($('#clean')),agent=enabled($('#access'))
  $('#local').textContent=clean||agent?'Text sharing enabled':'Local only'
  $('#save').textContent=off?'Pasted without saving to history':'Saved in encrypted history'
  $('#share').textContent=[clean?'Anthropic receives your transcript for cleanup.':'',agent?'Your agent can share '+(off?'previously saved':'saved')+' entries with its provider.':''].filter(Boolean).join(' ')||'None. Your transcript stays on this Mac.'
  $('#privacyResult').hidden=true
}
all('.switch').forEach(b=>b.onclick=()=>{
  const state=String(!enabled(b))
  b.setAttribute('aria-checked',state)
  if(b.id==='clean'||b.id==='cleanupPrivacy'){
    $('#clean').setAttribute('aria-checked',state)
    $('#cleanupPrivacy').setAttribute('aria-checked',state)
    updatePhrase()
  }
  updatePrivacy()
  renderAnswer()
})
$('#testprivacy').onclick=()=>{
  const output=enabled($('#clean'))?'Book the studio for Friday.':'Um, book the studio for Friday.'
  const ok=saveDemo('Notion',output)
  const area=$('#privacyResult')
  area.hidden=false
  area.replaceChildren(elem('small',ok?'Added to sample history':'Off the Record · History unchanged'),'“'+output+'”')
}
$('.testrow a').onclick=()=>resetFilters()
const menu=$('#menu')
function toggleNav(open){
  $('.links').classList.toggle('open',open)
  menu.setAttribute('aria-expanded',String(open))
  menu.innerHTML=icon(open?'x':'menu')
}
menu.onclick=()=>toggleNav(!$('.links').classList.contains('open'))
document.addEventListener('click',e=>{if(!e.composedPath().includes(menu)&&$('.links').classList.contains('open'))toggleNav(false)})
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&$('.links').classList.contains('open')){toggleNav(false);menu.focus()}})
const navLinks=all('.links a')
const navTargets=navLinks.map(a=>$(a.hash))
const header=$('header'), progressBar=$('#progress')
let activeLink=null, pending=false
function progress(){
  const limit=document.documentElement.scrollHeight-innerHeight
  const pct=Math.min(1,Math.max(0,scrollY/Math.max(1,limit)))
  let index=navTargets.findLastIndex(section=>section.getBoundingClientRect().top<=innerHeight*.35)
  if(pct>.99)index=navTargets.length-1
  const next=navLinks[index]
  header.classList.toggle('scrolled',scrollY>10)
  progressBar.style.transform='scaleX('+pct+')'
  if(activeLink!==next){
    activeLink?.removeAttribute('aria-current')
    next?.setAttribute('aria-current','location')
    activeLink=next
  }
  pending=false
}
function scheduleProgress(){
  if(pending)return
  pending=true
  requestAnimationFrame(progress)
}
window.addEventListener('scroll',scheduleProgress,{passive:true})
window.addEventListener('resize',scheduleProgress)
progress()


'use strict';
// Local examples only; no clipboard, permission or network APIs.
const seed=[
 {id:1,kind:'text',source:'文本编辑',title:'项目备忘',body:'让复制粘贴保持连贯。\n记录灵感，收集链接，随时取用。',favorite:true},
 {id:2,kind:'link',source:'Google Chrome',title:'项目文档',body:'https://example.org/project',favorite:false},
 {id:3,kind:'image',source:'Google Chrome',title:'图标方案',body:'轻巧粘贴 应用图标',favorite:true},
 {id:4,kind:'file',source:'访达',title:'项目资料.zip',body:'设计评审 · 产品反馈',favorite:false},
 {id:5,kind:'text',source:'文本编辑',title:'本周计划',body:'整理产品反馈\n为下一次灵感，留一点空间。',favorite:false},
 {id:6,kind:'link',source:'Google Chrome',title:'设计规范',body:'https://example.com/design',favorite:false}
];
const kinds=['all','text','link','image','file'],labels={all:'全部',text:'文本',link:'链接',image:'图片',file:'文件'},symbols={text:'☰',link:'↗',image:'▧',file:'▤'},icons={'文本编辑':'source-textedit.png','Google Chrome':'source-chrome.png','访达':'source-finder.png'};
const demo=document.querySelector('#try-lite-paste'),search=demo.querySelector('#search'),strip=demo.querySelector('#demo-cards');
let entries=structuredClone(seed),kind='all',app='all',favorites=false,query='',selection=new Set([1]),current=1,anchor=1,shown=[],menu=null,resetScroll=false;
const $=selector=>demo.querySelector(selector);
// Foundation localizedStandardCompare order verified for the app's fixtures.
function apps(){return ['访达','文本编辑','Google Chrome'].filter(source=>entries.some(e=>e.source===source));}
function results(){const q=query.trim().toLocaleLowerCase();return entries.filter(e=>(kind==='all'||e.kind===kind)&&(app==='all'||e.source===app)&&(!favorites||e.favorite)&&(!q||`${e.title} ${e.body} ${e.source}`.toLocaleLowerCase().includes(q)));}
function one(id){current=id??null;anchor=current;selection=new Set(id==null?[]:[id]);}
function first(){one(results()[0]?.id);resetScroll=true;}
function focusSearch(){search.focus({preventScroll:true});}
function focusCards(){strip.focus({preventScroll:true});}
function notice(message){$('#demo-status').textContent=message;}
function closeMenus(){menu=null;demo.querySelectorAll('.demo-popover').forEach(x=>{x.hidden=true;});demo.querySelectorAll('[aria-expanded]').forEach(x=>x.setAttribute('aria-expanded','false'));}
function setType(value){kind=value;app='all';if(value==='image')query='';if(value==='all')favorites=false;closeMenus();first();render();focusSearch();}
function cycleType(direction){favorites=false;setType(kinds[(kinds.indexOf(kind)+direction+kinds.length)%kinds.length]);}
function setApplication(value){app=value;kind='all';closeMenus();first();render();focusSearch();}
function cycleApplication(){favorites=false;const order=['all',...apps()];setApplication(order[(Math.max(0,order.indexOf(app))+1)%order.length]);}
function clearApplication(){app='all';closeMenus();first();render();focusSearch();}
function clearFilters(){kind='all';app='all';favorites=false;closeMenus();first();render();focusSearch();}
function toggleFavorites(){favorites=!favorites;closeMenus();first();render();focusSearch();}
function openPanel(){query='';kind='all';app='all';favorites=false;closeMenus();first();render();focusSearch();}
function selectedEntry(){return selection.size===1?shown.find(e=>selection.has(e.id)):null;}
function preview(entry){if(!entry)return;one(entry.id);render();focusSearch();}
function choose(entry,event){
 if(!event.shiftKey&&!event.metaKey){preview(entry);return;}
 if(event.shiftKey){const ids=shown.map(e=>e.id),a=Math.max(0,ids.indexOf(anchor)),b=ids.indexOf(entry.id);selection=new Set(ids.slice(Math.min(a,b),Math.max(a,b)+1));}
 else{if(selection.has(entry.id))selection.delete(entry.id);else selection.add(entry.id);anchor=entry.id;}
 current=entry.id;render();focusCards();
}
function keepVisible(){const node=strip.querySelector(`[data-entry="${current}"]`);if(!node)return;const left=node.offsetLeft-strip.offsetLeft,right=left+node.offsetWidth;if(left<strip.scrollLeft)strip.scrollLeft=left;else if(right>strip.scrollLeft+strip.clientWidth)strip.scrollLeft=right-strip.clientWidth;}
function move(step,extend=false){
 if(!shown.length)return;const ids=shown.map(e=>e.id),index=Math.max(0,ids.indexOf(current)),next=ids[Math.max(0,Math.min(ids.length-1,index+step))];
 if(extend){const a=Math.max(0,ids.indexOf(anchor??current)),b=ids.indexOf(next);selection=new Set(ids.slice(Math.min(a,b),Math.max(a,b)+1));current=next;}else one(next);
 render();if(query==='')focusSearch();else focusCards();keepVisible();notice(`第 ${shown.findIndex(e=>e.id===current)+1} 条 · ${shown.find(e=>e.id===current)?.title??''}`);
}
function edge(last){one((last?shown.at(-1):shown[0])?.id);render();if(query==='')focusSearch();else focusCards();keepVisible();}
function favoriteSelected(){if(!selection.size)return;const remove=[...selection].every(id=>entries.find(e=>e.id===id)?.favorite);entries.forEach(e=>{if(selection.has(e.id))e.favorite=!remove;});render();}
function removeSelected(){if(!selection.size)return;entries=entries.filter(e=>!selection.has(e.id));one(results()[0]?.id);render();focusCards();notice('所选示例已移除，可点“重新体验”恢复');}
function showMenu(name){const next=menu===name?null:name;closeMenus();if(!next)return;menu=next;$('#'+next+'-popover').hidden=false;demo.querySelector(`[data-menu="${next}"]`)?.setAttribute('aria-expanded','true');if(next==='application'){$('#application-search').value='';renderApplications();$('#application-search').focus({preventScroll:true});}else if(next==='type'){$(`#type-popover [data-kind="${kind}"]`).focus({preventScroll:true});}else if(next==='help'){$('#help-popover button').focus({preventScroll:true});}}
function rename(){const entry=selectedEntry();if(!entry)return;closeMenus();menu='rename';$('#rename-popover').hidden=false;const input=$('#rename-input');input.value=entry.title;input.focus({preventScroll:true});input.select();}
function saveRename(){const entry=selectedEntry();if(entry)entry.title=$('#rename-input').value.trim()||entry.title;closeMenus();render();focusSearch();}
function chip(label,clear,icon){
 const item=document.createElement('span');item.className='filter-chip';item.title=label;
 if(icon){const image=document.createElement('img');image.src='assets/'+icon;image.alt=label;item.append(image);}else{const text=document.createElement('span');text.textContent=label;item.append(text);}
 const button=document.createElement('button');button.type='button';button.textContent='×';button.setAttribute('aria-label','清除'+label+'筛选');button.addEventListener('click',()=>{clear();first();render();focusSearch();});item.append(button);return item;
}
function renderApplications(){
 const list=$('#application-list'),q=$('#application-search').value.trim().toLocaleLowerCase();list.replaceChildren();
 for(const source of ['all',...apps()]){const title=source==='all'?'全部应用':source;if(q&&!title.toLocaleLowerCase().includes(q))continue;const button=document.createElement('button');button.type='button';button.className='application-row';button.setAttribute('aria-pressed',String(app===source));
  if(source!=='all'){const image=document.createElement('img');image.src='assets/'+icons[source];image.alt='';button.append(image);}
  const text=document.createElement('span');text.textContent=title;const count=document.createElement('small');count.textContent=String(entries.filter(e=>source==='all'||e.source===source).length);button.append(text,count);button.addEventListener('click',()=>setApplication(source));list.append(button);
 }
}
function render(){
 shown=results();const ids=new Set(shown.map(e=>e.id));selection=new Set([...selection].filter(id=>ids.has(id)));if(!ids.has(current)||!selection.size)one(shown[0]?.id);
 search.value=query;$('#query-clear').hidden=query==='';
 demo.querySelectorAll('[data-kind]').forEach(b=>{const active=b.dataset.kind===kind;b.classList.toggle('active',active);b.setAttribute('aria-pressed',String(active));b.setAttribute('aria-label',labels[b.dataset.kind]);});
 const fav=$('#favorites');fav.setAttribute('aria-pressed',String(favorites));fav.textContent=favorites?'★':'☆';const appButton=$('#applications');appButton.replaceChildren();appButton.title=app==='all'?'按应用筛选 · ⌘⇧G':app+' · ⌘⇧G';appButton.classList.toggle('active',app!=='all');
 if(app!=='all'){const image=document.createElement('img');image.src='assets/'+icons[app];image.alt=app;appButton.append(image);}else appButton.textContent='▣';
 const chips=$('#active-filters');chips.replaceChildren();if(kind!=='all')chips.append(chip(labels[kind],()=>{kind='all';}));if(app!=='all')chips.append(chip(app,()=>{app='all';},icons[app]));if(favorites)chips.append(chip('收藏',()=>{favorites=false;}));chips.hidden=!chips.children.length;
 const oldOffset=strip.scrollLeft;strip.replaceChildren();
 shown.forEach((entry,index)=>{
  const card=document.createElement('article');card.className='sample-card'+(selection.has(entry.id)?' is-selected':'');card.dataset.entry=entry.id;card.dataset.source=entry.source;
  const takeButton=document.createElement('button');takeButton.type='button';takeButton.className='card-take';takeButton.setAttribute('aria-label',entry.title);takeButton.setAttribute('aria-pressed',String(selection.has(entry.id)));takeButton.tabIndex=-1;takeButton.addEventListener('click',event=>choose(entry,event));
  const head=document.createElement('div');head.className='sample-head';const text=document.createElement('span');const type=document.createElement('strong');type.textContent=symbols[entry.kind]+' '+labels[entry.kind];const source=document.createElement('small');source.textContent=entry.source;text.append(type,source);const icon=document.createElement('img');icon.src='assets/'+icons[entry.source];icon.alt='';head.append(text,icon);
  const content=document.createElement('div');content.className='sample-content';if(entry.kind==='image'){const image=document.createElement('img');image.src='assets/icon.png?v=stacked-pages-01';image.alt=entry.title;content.append(image);}else{const title=document.createElement('strong');title.textContent=entry.title;content.append(title,document.createTextNode(entry.body));}takeButton.append(head,content);
  const footer=document.createElement('div');footer.className='sample-meta';const time=document.createElement('span');time.textContent='09:41';const star=document.createElement('button');star.type='button';star.className='sample-star';star.textContent=entry.favorite?'★':'☆';star.setAttribute('aria-label',(entry.favorite?'取消收藏':'收藏')+entry.title);star.setAttribute('aria-pressed',String(entry.favorite));star.addEventListener('click',()=>{entry.favorite=!entry.favorite;render();focusSearch();});const number=document.createElement('span');number.textContent=index<9?'⌘'+(index+1):'';footer.append(time,star,number);card.append(takeButton,footer);strip.append(card);
 });
 if(!shown.length){const empty=document.createElement('p');empty.className='empty';empty.textContent=entries.length?'没有匹配内容，试试其他类型或关键词。':'还没有片段，点“重新体验”恢复示例。';strip.append(empty);}
 $('#demo-count').textContent=selection.size>1?`已选 ${selection.size} 项`:`${shown.length} 条`;strip.scrollLeft=resetScroll?0:oldOffset;resetScroll=false;renderApplications();
}
demo.querySelectorAll('[data-kind]').forEach(b=>b.addEventListener('click',()=>setType(b.dataset.kind)));
search.addEventListener('input',()=>{query=search.value;first();render();});
$('#query-clear').addEventListener('click',()=>{query='';first();render();focusSearch();});
$('#favorites').addEventListener('click',toggleFavorites);
demo.querySelectorAll('[data-menu]').forEach(b=>b.addEventListener('click',()=>showMenu(b.dataset.menu)));
$('#application-search').addEventListener('input',renderApplications);$('#clear-filters').addEventListener('click',clearFilters);
$('#demo-reset').addEventListener('click',()=>{entries=structuredClone(seed);notice('');openPanel();});
$('#rename-save').addEventListener('click',saveRename);demo.querySelectorAll('[data-dismiss-menu]').forEach(b=>b.addEventListener('click',()=>{closeMenus();focusSearch();}));
document.querySelector('a[href="#try-lite-paste"]')?.addEventListener('click',focusSearch);
strip.addEventListener('pointerdown',event=>{if(event.target===strip)focusCards();});
demo.addEventListener('keydown',event=>{
 if(event.isComposing||event.keyCode===229||event.ctrlKey)return;
 const input=event.target instanceof HTMLInputElement||event.target instanceof HTMLTextAreaElement,editingSearch=event.target===search,command=event.metaKey,shift=event.shiftKey,option=event.altKey,key=event.key.toLowerCase(),code=event.code;
 const act=action=>{event.preventDefault();event.stopPropagation();action();};
 if(command&&shift&&code==='KeyV'&&!option){act(focusSearch);return;}
 if(menu==='rename'){if(event.key==='Enter')act(saveRename);else if(event.key==='Escape')act(()=>{closeMenus();focusSearch();});return;}
 if(option){if(!command&&shift&&code==='KeyG')act(clearApplication);return;}
 if(command){
  if(key==='?'||(shift&&code==='Slash')){act(()=>showMenu('help'));return;}
  if(shift&&code==='KeyD'){act(toggleFavorites);return;}if(shift&&code==='KeyG'){act(cycleApplication);return;}if(menu==='application')return;
  if(/^Digit[1-9]$/.test(code)){act(()=>{if(selection.size<=1&&shown[Number(code.slice(-1))-1])preview(shown[Number(code.slice(-1))-1],shift);});return;}if(shift)return;
  if(event.key==='ArrowUp'){act(()=>edge(false));return;}if(event.key==='ArrowDown'){act(()=>edge(true));return;}
  if(code==='KeyF'){act(()=>editingSearch?showMenu('type'):focusSearch());return;}if(code==='KeyR'){act(rename);return;}if(code==='KeyD'){act(favoriteSelected);return;}
  if(code==='KeyA'&&!input){act(()=>{selection=new Set(shown.map(e=>e.id));render();});return;}if(code==='KeyC'&&!input){act(()=>preview(selectedEntry(),false,true));return;}return;
 }
 if(event.key==='Escape'){act(()=>{closeMenus();focusSearch();});return;}if(event.key==='Tab'){act(()=>cycleType(shift?-1:1));return;}
 if(menu==='type'){
  if(event.key==='ArrowDown'||event.key==='ArrowUp'){act(()=>{const buttons=[...$('#type-popover').querySelectorAll('button')],index=buttons.indexOf(document.activeElement);buttons[(index+(event.key==='ArrowDown'?1:-1)+buttons.length)%buttons.length].focus({preventScroll:true});});}return;
 }
 if(menu==='application'||menu==='help'||(input&&!editingSearch))return;
 if(event.key==='Enter'){act(()=>preview(selectedEntry(),shift));return;}if(event.key==='ArrowDown'){act(focusCards);return;}
 if(event.key==='ArrowLeft'||event.key==='ArrowRight'){const direction=event.key==='ArrowLeft'?-1:1;if(editingSearch&&query){const caret=search.selectionStart,end=search.selectionEnd;if(caret!==end||(direction<0?caret!==0:caret!==search.value.length))return;}act(()=>move(direction,shift));return;}
 if(event.key==='Backspace'||event.key==='Delete'){if(editingSearch){if(event.key==='Backspace'&&!shift&&!search.value&&(kind!=='all'||app!=='all'||favorites))act(clearFilters);}else if(!input)act(removeSelected);return;}
 if(!input&&event.key.length===1){act(()=>{query+=event.key;first();render();focusSearch();search.setSelectionRange(query.length,query.length);});}
});
render();

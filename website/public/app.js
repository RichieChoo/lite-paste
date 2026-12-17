'use strict';
const examples = [
 {id:1,kind:'text',source:'文本编辑',title:'项目备忘',body:'让复制粘贴保持连贯。\n记录灵感，收集链接，随时取用。',favorite:true},
 {id:2,kind:'link',source:'Google Chrome',title:'项目文档',body:'example.org/project',favorite:false},
 {id:3,kind:'image',source:'Google Chrome',title:'图标设计',body:'Lite Paste 应用图标',favorite:false},
 {id:4,kind:'file',source:'访达',title:'项目资料.zip',body:'设计评审 · 产品反馈',favorite:false}
];
let kind='all',favorites=false;
const labels={text:'文本',link:'链接',image:'图片',file:'文件'};
const sourceIcons={'文本编辑':'source-textedit.png','Google Chrome':'source-chrome.png','访达':'source-finder.png'};
const search=document.querySelector('#search'), source=document.querySelector('#source');
const container=document.querySelector('#demo-cards');
function syncTypes(){document.querySelectorAll('[data-kind]').forEach(b=>{const active=b.dataset.kind===kind;b.classList.toggle('active',active);b.setAttribute('aria-pressed',String(active));});}
function syncFavorites(){const b=document.querySelector('#favorites');b.setAttribute('aria-pressed',String(favorites));b.textContent=favorites?'★ 收藏':'☆ 收藏';}
function clearFilters(){kind='all';source.value='all';favorites=false;syncTypes();syncFavorites();render(true);}
function chip(label,clear,icon){
 const item=document.createElement('span');item.className='filter-chip';item.title=label;
 if(icon){const image=document.createElement('img');image.src='assets/'+icon;image.alt=label;image.width=20;image.height=20;item.append(image);}
 else {const text=document.createElement('span');text.textContent=label;item.append(text);}
 const button=document.createElement('button');button.type='button';button.textContent='×';button.setAttribute('aria-label','清除'+label+'筛选');
 button.addEventListener('click',()=>{clear();syncTypes();syncFavorites();render(true);search.focus();});item.append(button);return item;
}
function render(reset=false){
 const query=search.value.trim().toLocaleLowerCase();
 const shown=examples.filter(e=>(kind==='all'||e.kind===kind)&&(source.value==='all'||e.source===source.value)&&(!favorites||e.favorite)&&`${e.title} ${e.body} ${e.source}`.toLocaleLowerCase().includes(query));
 const previousOffset=container.scrollLeft;container.replaceChildren();
 shown.forEach((e,index)=>{
  const card=document.createElement('article');card.className='sample-card'+(index===0?' first-result':'');card.dataset.source=e.source;
  const head=document.createElement('div');head.className='sample-head';const title=document.createElement('span');title.textContent=`${labels[e.kind]} · ${e.source}`;
  const star=document.createElement('button');star.type='button';star.textContent=e.favorite?'★':'☆';star.setAttribute('aria-label',`${e.favorite?'取消收藏':'收藏'}${e.title}`);star.setAttribute('aria-pressed',String(e.favorite));star.dataset.id=e.id;
  star.addEventListener('click',()=>{e.favorite=!e.favorite;render();const updated=container.querySelector(`[data-id="${e.id}"]`);if(updated)updated.focus({preventScroll:true});else document.querySelector('#favorites').focus();});head.append(title,star);
  const content=document.createElement('div');content.className='sample-content';
  if(e.kind==='image'){const img=document.createElement('img');img.src='assets/icon.png?v=stacked-pages-01';img.alt='Lite Paste 图标设计示例';img.width=90;img.height=90;content.append(img);}
  else{const strong=document.createElement('strong');strong.textContent=e.title;content.append(strong,document.createTextNode(e.body));}
  card.append(head,content);container.append(card);
 });
 if(!shown.length){const empty=document.createElement('p');empty.className='empty';empty.textContent='没有匹配内容，试试其他类型或应用。';container.append(empty);}
 const chips=document.querySelector('#active-filters');chips.replaceChildren();
 if(kind!=='all')chips.append(chip(labels[kind],()=>{kind='all';}));
 if(source.value!=='all')chips.append(chip(source.value,()=>{source.value='all';},sourceIcons[source.value]));
 if(favorites)chips.append(chip('收藏',()=>{favorites=false;}));
 chips.hidden=chips.children.length===0;
 document.querySelector('#demo-status').textContent=`${shown.length} 条示例${favorites?' · 只看收藏':''}。类型与应用二选一；标签可点 × 移除。收藏变化仅在当前页面有效。`;
 container.scrollLeft=reset?0:previousOffset;
}
document.querySelectorAll('[data-kind]').forEach(b=>b.addEventListener('click',()=>{kind=b.dataset.kind;source.value='all';syncTypes();render(true);}));
source.addEventListener('change',()=>{kind='all';syncTypes();render(true);});
search.addEventListener('input',()=>render(true));
search.addEventListener('keydown',e=>{if(e.key==='Backspace'&&!e.isComposing&&!e.ctrlKey&&!e.metaKey&&!e.altKey&&!e.shiftKey&&search.value===''){e.preventDefault();clearFilters();}});
document.querySelector('#favorites').addEventListener('click',()=>{favorites=!favorites;syncFavorites();render(true);});
render();

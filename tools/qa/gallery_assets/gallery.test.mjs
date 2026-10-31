import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const here=path.dirname(fileURLToPath(import.meta.url));
let createdImages=0;
class Element{
  constructor(tag='div'){this.tagName=tag;this.children=[];this.attrs={};this.listeners={};this.hidden=false;this.textContent='';this.className='';this.classList={add:x=>{this.className+=' '+x},toggle:x=>{this.active=!this.active;return this.active}};if(tag==='img')createdImages++;}
  appendChild(x){this.children.push(x);return x}
  replaceChildren(){this.children=[]}
  setAttribute(k,v){this.attrs[k]=v}
  removeAttribute(k){delete this.attrs[k];if(k==='src')delete this.src;if(k==='href')delete this.href}
  addEventListener(k,f){this.listeners[k]=f}
  fire(k,value){this.listeners[k]?.({preventDefault(){},target:{value}})}
}
const ids=['catalogue-data','summary','pages','collections','overview-links','overview-groups','group-links','title','tags','note','reference-caption','current-caption','reference','current','reference-open','current-open','reference-empty','current-empty','raw','ref-raw','pair','phone-pair','state','evidence','desktop','mobile','previous','next','stack','filter','scope-all','scope-changed'];
const nodes=Object.fromEntries(ids.map(id=>[id,new Element(['reference','current'].includes(id)?'img':'div')]));
const pages=[{id:'main_menu',title:'Home',group:'menu'},{id:'equipment_hat_none',title:'Hats · None',group:'equipment',category_title:'Hats',item_id:'hat_none'},{id:'equipment_hat_beanie',title:'Hats · Cozy Beanie',group:'equipment',category_title:'Hats',item_id:'hat_beanie'}];
const entries=pages.flatMap(p=>['desktop','mobile'].map(o=>({id:p.id,title:p.title,orientation:o,actual:p.id==='main_menu'?`${o}.jpg`:null,reference:p.id==='equipment_hat_none'?null:`${p.id}-${o}.png`,reference_kind:p.id==='main_menu'?'full_page':'item_design',source_iteration:p.id==='main_menu'?7:null,current_capture_status:p.id==='main_menu'&&o==='mobile'?'pending':'accepted',dimensions:[160,90],capture_sha256:'a'.repeat(64),capture_provenance:p.id==='main_menu'?{captured_at:'2026-10-08T09:00:00Z',build_sha256:'b'.repeat(64)}:null})));
nodes['catalogue-data'].textContent=JSON.stringify({pages,entries,affected_routes:['main_menu'],accepted_views:2,pending_current_views:4,prior_collections:[],overviews:[{path:'all.jpg',group:'all',title:'All pages'},{path:'six.jpg',group:'group-01',title:'Pages 1–6'}]});
const location={hash:''},handlers={};
const context={document:{getElementById:id=>nodes[id],createElement:t=>new Element(t),body:new Element('body')},location,history:{replaceState(_a,_b,h){location.hash=h}},window:{addEventListener(k,f){handlers[k]=f}},URLSearchParams,Map,Set};
vm.runInNewContext(fs.readFileSync(path.join(here,'gallery.js'),'utf8'),context);
assert.equal(createdImages,2);assert.equal(nodes.current.src,'desktop.jpg');
assert.equal(nodes['overview-links'].children[0].href,'all.jpg');assert.equal(nodes['group-links'].children[0].href,'six.jpg');assert.equal(nodes['overview-groups'].hidden,false);assert.match(nodes['overview-links'].children[0].textContent,/JPEG/);
const flatten=node=>node.children.flatMap(child=>[child,...flatten(child)]);
const links=flatten(nodes.pages).filter(x=>x.tagName==='a');assert.equal(links.length,3);
links[1].fire('click');assert.equal(nodes.current.src,undefined);assert.equal(nodes.reference.src,undefined);assert.equal(nodes['current-open'].hidden,true);assert.equal(nodes['current-empty'].hidden,false);assert.equal(nodes.raw.hidden,true);
links[2].fire('click');assert.equal(nodes.current.src,undefined);assert.equal(nodes.reference.src,'equipment_hat_beanie-desktop.png');assert.equal(nodes['reference-caption'].textContent,'REFERENCE · ITEM DESIGN');
nodes.mobile.fire('click');assert.equal(nodes.reference.src,'equipment_hat_beanie-mobile.png');
links[0].fire('click');assert.equal(nodes.current.src,'mobile.jpg');assert.match(nodes['current-caption'].textContent,/PREVIOUS CAPTURE/);assert.match(nodes.note.textContent,/not accepted for this iteration/);
for(let i=0;i<100;i++){nodes.next.fire('click');nodes.desktop.fire('click');nodes.mobile.fire('click')}
assert.equal(createdImages,2);assert.equal(links.length,3);
nodes.filter.fire('input','Cozy');assert.equal(links[0].hidden,true);assert.equal(links[2].hidden,false);
location.hash='#page=main_menu&view=desktop';handlers.hashchange();assert.equal(nodes.current.src,'desktop.jpg');assert.equal(links[0].attrs['aria-current'],'page');
nodes.filter.fire('input','');nodes['scope-changed'].fire('click');assert.equal(links[0].hidden,false);assert.equal(links[1].hidden,true);assert.equal(links[2].hidden,true);nodes['scope-all'].fire('click');assert.equal(links[2].hidden,false);assert.equal(createdImages,2);
console.log('Gallery interaction contracts passed; two image nodes across100 page/orientation changes, overview links stay unloaded.');

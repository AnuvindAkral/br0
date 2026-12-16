import * as THREE from './assets/vendor/three.module.min.js';
const canvas = document.querySelector('#ribbon');
const stage = document.querySelector('.stage');
const story = document.querySelector('.story');
const motionButton = document.querySelector('#motion-toggle');
const label = document.querySelector('#scene-label');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
let paused = reduced.matches, visible = true, queued = false, disposed = false, pointer = 0, renderer;
try { renderer = new THREE.WebGLRenderer({canvas, alpha:true, antialias:true, powerPreference:'low-power'}); }
catch { stage.dataset.render = 'static'; motionButton.hidden = true; }
if (renderer) {
  motionButton.hidden = false;
  renderer.setPixelRatio(Math.min(devicePixelRatio, innerWidth < 760 ? 1.25 : 1.75));
  renderer.setClearColor(0xf6f8fb, 0);
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(33, 1, .1, 40);
  camera.position.set(0, 0, 12.8);
  scene.add(new THREE.AmbientLight(0xffffff, 2));
  const light = new THREE.DirectionalLight(0xffffff, 3.8);
  light.position.set(-3, 5, 5); scene.add(light);
  const fill = new THREE.DirectionalLight(0xb4cbdc, 1.4);
  fill.position.set(4,-2,3); scene.add(fill);
  const segments = 220;
  const geometry = new THREE.PlaneGeometry(1,1,segments,1);
  const material = new THREE.MeshStandardMaterial({color:0xbd362e, roughness:.34, metalness:.16, side:THREE.DoubleSide});
  const ribbon = new THREE.Mesh(geometry,material); scene.add(ribbon);
  const position = geometry.attributes.position;
  const center = new THREE.Vector3(), tangent = new THREE.Vector3(), across = new THREE.Vector3();
  function shape(progress) {
    for (let row=0;row<2;row++) for(let i=0;i<=segments;i++) {
      const t=i/segments, turn=t*Math.PI*(2.3-progress*.28)+.22;
      center.set(Math.sin(turn)*(2.5-.25*progress),2.8-t*5.6,Math.cos(turn)*.8);
      tangent.set(Math.cos(turn)*2.5*Math.PI*2.3,-5.6,-Math.sin(turn)*.8*Math.PI*2.3).normalize();
      across.set(-tangent.y,tangent.x,Math.sin(t*Math.PI*4+progress)*.7).normalize();
      const width=(row===0?-.24:.24)*(.8+Math.sin(t*Math.PI)*.35);
      position.setXYZ(row*(segments+1)+i,center.x+across.x*width,center.y+across.y*width,center.z+across.z*width);
    }
    position.needsUpdate=true; geometry.computeVertexNormals();
  }
  function render() {
    queued=false;
    if(disposed||!visible||document.hidden)return;
    const rect=stage.getBoundingClientRect();
    if(!rect.width||!rect.height)return;
    renderer.setSize(rect.width,rect.height,false);
    camera.aspect=rect.width/rect.height; camera.updateProjectionMatrix();
    const sr=story.getBoundingClientRect();
    const progress=paused?.35:THREE.MathUtils.clamp(-sr.top/Math.max(1,sr.height-innerHeight),0,1);
    shape(progress); ribbon.rotation.set(.16+progress*.14,-.18+pointer*.1,-.19+progress*.24);
    ribbon.position.set(.04+progress*.25,.05,0);
    const phase=progress<.25?0:progress<.65?1:2;
    label.textContent=['Your words, taking shape','A source, kept in view','A draft, ready for your review'][phase];
    stage.dataset.phase=String(phase); renderer.render(scene,camera);
    stage.classList.add('scene-ready'); stage.dataset.render='webgl';
  }
  function requestRender(){if(!queued&&!disposed){queued=true;requestAnimationFrame(render);}}
  const observer=new IntersectionObserver(([entry])=>{visible=entry.isIntersecting;if(visible)requestRender();}); observer.observe(stage);
  const resize=new ResizeObserver(requestRender); resize.observe(stage);
  const scroll=()=>{if(!paused&&visible)requestRender();};
  const move=event=>{if(!paused&&visible){pointer=(event.clientX/innerWidth-.5)*2;requestRender();}};
  const visibility=()=>{if(!document.hidden)requestRender();};
  const updateMotion=()=>{motionButton.textContent=paused?'Enable motion':'Pause motion';motionButton.setAttribute('aria-pressed',String(paused));requestRender();};
  motionButton.addEventListener('click',()=>{paused=!paused;pointer=0;updateMotion();});
  reduced.addEventListener('change',event=>{paused=event.matches;updateMotion();});
  addEventListener('scroll',scroll,{passive:true}); addEventListener('pointermove',move,{passive:true});
  document.addEventListener('visibilitychange',visibility);
  canvas.addEventListener('webglcontextlost',event=>{event.preventDefault();stage.classList.remove('scene-ready');stage.dataset.render='static';});
  canvas.addEventListener('webglcontextrestored',requestRender);
  addEventListener('pagehide',event=>{if(event.persisted)return;disposed=true;observer.disconnect();resize.disconnect();removeEventListener('scroll',scroll);removeEventListener('pointermove',move);document.removeEventListener('visibilitychange',visibility);geometry.dispose();material.dispose();renderer.dispose();});
  updateMotion();
}

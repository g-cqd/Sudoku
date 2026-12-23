const CLEAN=0,CHECK=1,DIRTY=2;
let activeObserver=null,batchDepth=0;
const pendingEffects=new Set();
function trackDep(dep){
  if(!activeObserver)return;
  if(!activeObserver.deps.has(dep)){activeObserver.deps.add(dep);dep.subs.add(activeObserver);}
}
function clearDeps(obs){for(const d of obs.deps)d.subs.delete(obs);obs.deps.clear();}
function markSub(sub,state){
  if(sub.state>=state)return;
  sub.state=state;
  if(sub.isEffect){pendingEffects.add(sub);return;}
  for(const next of sub.subs)markSub(next,CHECK);
}
function flushEffects(){
  if(batchDepth>0)return;
  while(pendingEffects.size>0){
    const q=Array.from(pendingEffects);pendingEffects.clear();
    for(const eff of q){if(!eff.disposed&&shouldUpdate(eff))runEffect(eff);}
  }
}
function shouldUpdate(node){
  if(node.state===CLEAN)return false;
  if(node.state===DIRTY)return true;
  for(const dep of node.deps){
    if(dep.isComputed){
      const prevVer=dep.version;
      updateComputed(dep);
      if(dep.version!==prevVer)return true;
    }
  }
  node.state=CLEAN;
  return false;
}
function updateComputed(node){
  if(!shouldUpdate(node))return;
  const prevObs=activeObserver;
  clearDeps(node);
  activeObserver=node;
  let next;
  try{next=node.fn();}finally{activeObserver=prevObs;}
  node.state=CLEAN;
  if(!Object.is(next,node.value)){
    node.value=next;
    node.version++;
    for(const sub of node.subs)markSub(sub,DIRTY);
  }
}
function runEffect(eff){
  if(eff.disposed)return;
  const prevObs=activeObserver;
  clearDeps(eff);
  activeObserver=eff;
  try{eff.fn();}finally{activeObserver=prevObs;eff.state=CLEAN;}
}
export function signal(initial){
  const node={value:initial,subs:new Set(),version:0,isComputed:false};
  const read=()=>{trackDep(node);return node.value;};
  read.set=(next)=>{
    const val=typeof next==="function"?next(node.value):next;
    if(Object.is(val,node.value))return;
    node.value=val;node.version++;
    for(const sub of node.subs)markSub(sub,DIRTY);
    flushEffects();
  };
  read.peek=()=>node.value;
  return read;
}
export function computed(fn){
  const node={fn,value:undefined,deps:new Set(),subs:new Set(),state:DIRTY,version:0,isComputed:true};
  const read=()=>{updateComputed(node);trackDep(node);return node.value;};
  read.peek=()=>{updateComputed(node);return node.value;};
  return read;
}
export function effect(fn){
  const eff={fn,deps:new Set(),state:DIRTY,isEffect:true,disposed:false};
  runEffect(eff);
  return()=>{eff.disposed=true;clearDeps(eff);pendingEffects.delete(eff);};
}
export function batch(fn){
  batchDepth++;
  try{fn();}finally{batchDepth--;if(batchDepth===0)flushEffects();}
}

export function createRuntime(ctx={}){
  const signals=new Map(),bindings=[],disposers=[],delegated=[];
  function defSignal(id,init){if(!signals.has(id))signals.set(id,signal(init));return signals.get(id);}
  function defDerived(id,fn){const c=computed(fn);signals.set(id,c);return c;}
  function get(id){const s=signals.get(id);return s?s():undefined;}
  function set(id,v){const s=signals.get(id);if(s&&s.set)s.set(v);else defSignal(id,v);}
  function bindText(id,fn){bindings.push({kind:"text",id,fn});}
  function bindAttr(id,name,fn){bindings.push({kind:"attr",id,name,fn});}
  function bindClass(id,cls,fn){bindings.push({kind:"class",id,cls,fn});}
  function start(root=document){
    for(const b of bindings){const els=root.querySelectorAll(`[data-es-b="${CSS.escape(b.id)}"]`);if(!els.length)continue;disposers.push(effect(()=>{const val=b.fn();for(const el of els){if(b.kind==="text"){const t=val==null?"":String(val);if(el.textContent!==t)el.textContent=t;}else if(b.kind==="attr"){if(val==null||val===false)el.removeAttribute(b.name);else el.setAttribute(b.name,val===true?"":String(val));}else if(b.kind==="class"){el.classList.toggle(b.cls,Boolean(val));}}}));}
  }
  function destroy(){for(const d of disposers)d();disposers.length=0;for(const[r,e,f]of delegated)r.removeEventListener(e,f);delegated.length=0;}
  return{defSignal,defDerived,get,set,batch,bindText,bindAttr,bindClass,start,destroy,dispatchMutation:(k,p)=>ctx.dispatchMutation?.(k,p),postWorker:(t,p)=>ctx.postWorker?.(t,p)};
}
export function boot(ctx = {}) {
  const rt = createRuntime(ctx);
  rt.defSignal("difficulty", 1);
  rt.defSignal("isSolved", false);
  rt.bindClass("sudoku", "sd-solved", () => Boolean(rt.get("isSolved")));
  rt.start();
  return rt;
}

const PUZZLE_OFFSET = 65536;
const SOLUTION_OFFSET = 65664;
const FLAGS_OFFSET = 65792;
const WORK_OFFSET = 65920;
const SCRATCH_OFFSET = 66496;
const RNG_OFFSET = 67040;
const DESC_BASE = 67200;
const MIN_DIFFICULTY = 1;
const MAX_DIFFICULTY = 10;

function spanDesc(slot, ptr, len) {
  const off = DESC_BASE + slot * 16;
  const dv = new DataView(wasm.memory.buffer);
  dv.setUint32(off, ptr, true);
  dv.setUint32(off + 4, 0, true);
  dv.setBigUint64(off + 8, BigInt(len), true);
  return off;
}

const rt = boot();

const complexityInput = document.getElementById("sd-complexity");
const btnDec = document.getElementById("sd-btn-dec");
const btnInc = document.getElementById("sd-btn-inc");
const cellInputs = new Array(81);

for (let pos = 0; pos < 81; pos++) {
  const x = pos % 9;
  const y = Math.floor(pos / 9);
  cellInputs[pos] = document.getElementById(`sd-${x}-${y}`);
}

let wasm = null;
const board = new Uint8Array(81);
const fixed = new Uint8Array(81);

function randomSeed64() {
  const buf = new Uint32Array(2);
  crypto.getRandomValues(buf);
  return (BigInt(buf[0]) << 32n) | BigInt(buf[1]);
}

function clampDifficulty(raw) {
  const n = Number.parseInt(String(raw), 10);
  if (!Number.isFinite(n)) return rt.get("difficulty");
  return Math.max(MIN_DIFFICULTY, Math.min(MAX_DIFFICULTY, n));
}

function syncDifficultyControls(diff) {
  rt.set("difficulty", diff);
  if (complexityInput && complexityInput.value !== String(diff)) {
    complexityInput.value = String(diff);
  }
  if (btnDec) btnDec.disabled = diff <= MIN_DIFFICULTY;
  if (btnInc) btnInc.disabled = diff >= MAX_DIFFICULTY;
}

function syncValidation() {
  if (!wasm) return;
  const memPuzzle = new Uint8Array(wasm.memory.buffer, PUZZLE_OFFSET, 81);
  memPuzzle.set(board);

  const conflicts = wasm.sudoku_conflict_mask(PUZZLE_OFFSET, 81n, spanDesc(0, FLAGS_OFFSET, 81));
  const flagView = new Uint8Array(wasm.memory.buffer, FLAGS_OFFSET, 81);
  const solved = conflicts === 0 && Boolean(wasm.sudoku_is_solved(PUZZLE_OFFSET, 81n));

  for (let pos = 0; pos < 81; pos++) {
    const el = cellInputs[pos];
    if (!el) continue;
    const bad = !fixed[pos] && flagView[pos] !== 0;
    el.classList.toggle("sd-conflict", bad);
    if (bad) {
      el.setAttribute("aria-invalid", "true");
    } else {
      el.removeAttribute("aria-invalid");
    }
  }
  rt.set("isSolved", solved);
}

function renderGrid() {
  for (let pos = 0; pos < 81; pos++) {
    const el = cellInputs[pos];
    if (!el) continue;
    const val = board[pos];
    const isFixed = fixed[pos] === 1;
    el.value = val === 0 ? "" : String(val);
    el.readOnly = isFixed;
    el.classList.toggle("sd-readonly", isFixed);
    el.classList.remove("sd-conflict");
    el.removeAttribute("aria-invalid");
  }
  syncValidation();
}

function generatePuzzle(difficulty) {
  const diff = clampDifficulty(difficulty);
  syncDifficultyControls(diff);
  if (!wasm) return;

  wasm.sudoku_generate(
    diff,
    randomSeed64(),
    spanDesc(1, PUZZLE_OFFSET, 81),
    spanDesc(2, SOLUTION_OFFSET, 81),
    spanDesc(3, WORK_OFFSET, 512),
    spanDesc(4, SCRATCH_OFFSET, 256),
    spanDesc(5, RNG_OFFSET, 2)
  );

  const generated = new Uint8Array(wasm.memory.buffer, PUZZLE_OFFSET, 81);
  for (let pos = 0; pos < 81; pos++) {
    board[pos] = generated[pos];
    fixed[pos] = generated[pos] !== 0 ? 1 : 0;
  }
  renderGrid();
}

function focusCell(x, y) {
  if (x < 0 || x > 8 || y < 0 || y > 8) return;
  const el = cellInputs[y * 9 + x];
  if (el) el.focus();
}

function setCellValue(pos, digit) {
  if (fixed[pos]) return;
  const next = digit >= 1 && digit <= 9 ? digit : 0;
  board[pos] = next;
  const el = cellInputs[pos];
  if (el) el.value = next === 0 ? "" : String(next);
  syncValidation();
}

function bindCellEvents() {
  for (let pos = 0; pos < 81; pos++) {
    const el = cellInputs[pos];
    if (!el) continue;
    const x = pos % 9;
    const y = Math.floor(pos / 9);

    el.addEventListener("keydown", (event) => {
      const { key, shiftKey } = event;
      if (key === "ArrowUp") {
        event.preventDefault();
        focusCell(x, y - 1);
        return;
      }
      if (key === "ArrowDown") {
        event.preventDefault();
        focusCell(x, y + 1);
        return;
      }
      if (key === "ArrowLeft") {
        event.preventDefault();
        focusCell(x - 1, y);
        return;
      }
      if (key === "ArrowRight") {
        event.preventDefault();
        focusCell(x + 1, y);
        return;
      }
      if (key === "Tab") {
        event.preventDefault();
        const nextPos = shiftKey ? pos - 1 : pos + 1;
        if (nextPos >= 0 && nextPos < 81) {
          focusCell(nextPos % 9, Math.floor(nextPos / 9));
        }
        return;
      }
      if (key >= "1" && key <= "9") {
        event.preventDefault();
        setCellValue(pos, Number(key));
        return;
      }
      if (key === "0" || key === " " || key === "Backspace" || key === "Delete") {
        event.preventDefault();
        setCellValue(pos, 0);
        return;
      }
      // Allow browser shortcuts (Cmd/Ctrl+R, etc.) while blocking stray printable characters
      if (!event.metaKey && !event.ctrlKey && !event.altKey && key.length === 1) {
        event.preventDefault();
      }
    });

    // Support virtual mobile numeric keypads cleanly
    el.addEventListener("input", () => {
      if (fixed[pos]) {
        el.value = board[pos] === 0 ? "" : String(board[pos]);
        return;
      }
      const match = el.value.match(/[1-9]/);
      setCellValue(pos, match ? Number(match[0]) : 0);
    });
  }
}

function bindPanelEvents() {
  if (complexityInput) {
    complexityInput.addEventListener("change", () => {
      generatePuzzle(complexityInput.value);
    });
    complexityInput.addEventListener("keydown", (event) => {
      if (event.key === "Enter") {
        event.preventDefault();
        generatePuzzle(complexityInput.value);
      }
    });
  }
  if (btnDec) {
    btnDec.addEventListener("click", () => {
      const cur = rt.get("difficulty");
      if (cur > MIN_DIFFICULTY) generatePuzzle(cur - 1);
    });
  }
  if (btnInc) {
    btnInc.addEventListener("click", () => {
      const cur = rt.get("difficulty");
      if (cur < MAX_DIFFICULTY) generatePuzzle(cur + 1);
    });
  }
}

async function initWasm() {
  const url = new URL("./sudoku.wasm", import.meta.url);
  let instance;
  try {
    const res = await fetch(url);
    if (WebAssembly.instantiateStreaming) {
      try {
        ({ instance } = await WebAssembly.instantiateStreaming(res.clone(), {}));
      } catch {
        const bytes = await res.arrayBuffer();
        ({ instance } = await WebAssembly.instantiate(bytes, {}));
      }
    } else {
      const bytes = await res.arrayBuffer();
      ({ instance } = await WebAssembly.instantiate(bytes, {}));
    }
  } catch (err) {
    console.error("Failed to load sudoku.wasm:", err);
    return;
  }
  wasm = instance.exports;
  generatePuzzle(MIN_DIFFICULTY);
}

bindCellEvents();
bindPanelEvents();
syncDifficultyControls(MIN_DIFFICULTY);
initWasm();
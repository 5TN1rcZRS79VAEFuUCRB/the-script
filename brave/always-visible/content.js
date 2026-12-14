// Always visible: pages always see a visible, focused window, and their animation frames and
// timers keep running at full speed when the tab is in the background or the window is hidden.
// Runs in every frame before the page's own scripts (manifest.json: world MAIN, document_start).
// Was a Violentmonkey userscript under LibreWolf; Brave loads it as its own small extension.
(() => {
  // Fakes go on the prototypes with native names, belong to the right realm, and toString
  // reports the original native source, so the page can't easily spot them. Every same-origin
  // frame gets the same patches: the moment a frame element is inserted, its new realm is
  // patched synchronously (before the page can read window[i]/frames[i]).
  // ponytail: frames made by innerHTML/outerHTML/insertAdjacentHTML or window.open() stay
  // unpatched; wrap those sinks too if a site uses them.
  const natives = new Map();
  const patched = new WeakSet();

  // Patch a window and every same-origin frame reachable from it.
  const patchFrames = (win) => {
    try {
      patch(win);
      for (let i = 0; i < win.length; i++) patchFrames(win[i]);
    } catch {} // cross-origin frame
  };

  // One background clock for all realms, running only while the tab is really hidden. A hidden
  // tab's own rAF is paused and its timers throttled (to once a second or less), and a page script
  // can't stop that, but a Web Worker's timer keeps near-real cadence, so while hidden the page's
  // rAF/timers are driven off it. While the tab is visible the clock is off and the browser's own
  // timers and frames run everything, so pages behave and load exactly as they would without this.
  const ticks = new Set();
  let worker = null, workerTried = false;
  const setHidden = (hidden) => {
    if (!workerTried) {
      workerTried = true;
      try {
        const src = 'let h;onmessage=e=>{clearInterval(h);if(e.data)h=setInterval(()=>postMessage(0),16)}';
        const url = URL.createObjectURL(new Blob([src], { type: 'text/javascript' }));
        worker = new Worker(url);
        URL.revokeObjectURL(url);
        worker.onmessage = () => { for (const t of ticks) { try { t(); } catch {} } };
      } catch {
        // ponytail: Worker blocked (CSP worker-src, as on GitHub). Then a hidden tab's timers stay
        // throttled like in any browser; pages only still see a visible, focused window.
      }
    }
    if (worker) worker.postMessage(hidden);
  };

  const disguise = (win, fake, real) => {
    Object.setPrototypeOf(fake, win.Function.prototype);
    natives.set(fake, real);
    return fake;
  };

  const replaceGetter = (win, proto, prop, impl) => {
    const desc = Object.getOwnPropertyDescriptor(proto, prop);
    const get = Object.getOwnPropertyDescriptor({ get [prop]() { return impl(this, desc.get); } }, prop).get;
    Object.defineProperty(proto, prop, { ...desc, get: disguise(win, get, desc.get) });
  };

  const patch = (win) => {
    try {
      if (patched.has(win.Document)) return;
    } catch {
      return; // cross-origin or no window
    }
    patched.add(win.Document);

    const fnProto = win.Function.prototype;
    const nativeToString = fnProto.toString;
    const toString = new Proxy(nativeToString, {
      apply: (fn, self, args) => Reflect.apply(fn, natives.get(self) ?? self, args),
    });
    fnProto.toString = disguise(win, toString, nativeToString);

    const docProto = win.Document.prototype;
    const nativeVisibility = Object.getOwnPropertyDescriptor(docProto, 'visibilityState').get;
    replaceGetter(win, docProto, 'hidden', () => false);
    replaceGetter(win, docProto, 'visibilityState', () => 'visible');
    const nativeHasFocus = docProto.hasFocus;
    const { hasFocus } = { hasFocus() { return true; } };
    docProto.hasFocus = disguise(win, hasFocus, nativeHasFocus);

    for (const El of [win.HTMLIFrameElement, win.HTMLFrameElement, win.HTMLObjectElement]) {
      replaceGetter(win, El.prototype, 'contentWindow', (el, get) => {
        const w = get.call(el);
        if (w) patch(w);
        return w;
      });
      replaceGetter(win, El.prototype, 'contentDocument', (el, get) => {
        const d = get.call(el);
        if (d) patch(d.defaultView);
        return d;
      });
    }

    // Patch frames reached via window[i]/frames[i], which skip the getters above. A same-origin
    // child frame's realm exists the instant its element is connected, so patch right after any
    // DOM insertion, before the page's next statement can read it.
    const wrapInsert = (proto, name) => {
      const orig = proto[name];
      if (typeof orig !== 'function') return;
      const fake = { [name](...args) {
        const r = orig.apply(this, args);
        patchFrames(win);
        return r;
      } }[name];
      proto[name] = disguise(win, fake, orig);
    };
    for (const name of ['appendChild', 'insertBefore', 'replaceChild']) wrapInsert(win.Node.prototype, name);
    for (const name of ['append', 'prepend', 'before', 'after', 'replaceWith', 'insertAdjacentElement']) wrapInsert(win.Element.prototype, name);

    // rAF and timers: the browser's own, plus the background clock while the tab is really hidden.
    // Each callback runs once, from whichever comes first.
    const now = () => win.performance.now();
    const realHidden = () => nativeVisibility.call(win.document) === 'hidden';
    const nativeReportError = win.reportError;
    const call = (cb, args) => {
      try { Reflect.apply(cb, win, args); } catch (e) { nativeReportError ? Reflect.apply(nativeReportError, win, [e]) : console.error(e); }
    };

    const nRaf = win.requestAnimationFrame, nCaf = win.cancelAnimationFrame;
    const frames = new Map();
    let rafSeq = 0;
    const runFrame = (id, t) => {
      const f = frames.get(id);
      if (!f) return;
      frames.delete(id);
      Reflect.apply(nCaf, win, [f.nid]);
      call(f.cb, [t]);
    };
    const raf = { requestAnimationFrame(cb) {
      if (typeof cb !== 'function') return Reflect.apply(nRaf, win, [cb]); // the browser's own TypeError
      const id = ++rafSeq;
      frames.set(id, { cb, nid: Reflect.apply(nRaf, win, [t => runFrame(id, t)]) });
      return id;
    } }.requestAnimationFrame;
    const caf = { cancelAnimationFrame(id) {
      const f = frames.get(id);
      if (f) { Reflect.apply(nCaf, win, [f.nid]); frames.delete(id); }
    } }.cancelAnimationFrame;
    win.requestAnimationFrame = disguise(win, raf, nRaf);
    win.cancelAnimationFrame = disguise(win, caf, nCaf);
    ticks.add(() => {
      if (!frames.size || !realHidden()) return;
      const t = now();
      for (const id of [...frames.keys()]) runFrame(id, t);
    });

    const nSetT = win.setTimeout, nSetI = win.setInterval, nClrT = win.clearTimeout, nClrI = win.clearInterval;
    // Keyed by the browser's own timer ids, and pages get those same ids. With a count of our own,
    // clearing a timer that had already fired reached the browser as some other live timer's id and
    // killed that one (Jellyfin's player lost its interval and stopped loading after 9 seconds).
    const timers = new Map();
    const fire = (id, fromClock) => {
      const x = timers.get(id);
      if (!x) return;
      if (x.repeat) {
        if (!fromClock && realHidden()) return; // while hidden the clock keeps the interval's pace
        x.next = now() + x.d;
      } else {
        timers.delete(id);
        Reflect.apply(nClrT, win, [id]);
      }
      call(x.cb, x.args);
    };
    const addTimer = (cb, delay, args, repeat) => {
      const d = Math.max(+delay || 0, 0);
      const id = Reflect.apply(repeat ? nSetI : nSetT, win, [() => fire(id, false), d]);
      timers.set(id, { cb, args, repeat, d, next: now() + d });
      return id;
    };
    // ponytail: a string callback (setTimeout("code")) goes straight to the browser and is not
    // kept running while hidden.
    const setT = { setTimeout(cb, delay, ...a) {
      return typeof cb === 'function' ? addTimer(cb, delay, a, false) : Reflect.apply(nSetT, win, [cb, delay, ...a]);
    } }.setTimeout;
    const setI = { setInterval(cb, delay, ...a) {
      return typeof cb === 'function' ? addTimer(cb, delay, a, true) : Reflect.apply(nSetI, win, [cb, delay, ...a]);
    } }.setInterval;
    const clear = (id) => {
      timers.delete(+id);
      Reflect.apply(nClrT, win, [id]); // clears intervals too: the browser keeps one list of ids
    };
    const clrT = { clearTimeout(id) { clear(id); } }.clearTimeout;
    const clrI = { clearInterval(id) { clear(id); } }.clearInterval;
    win.setTimeout = disguise(win, setT, nSetT);
    win.setInterval = disguise(win, setI, nSetI);
    win.clearTimeout = disguise(win, clrT, nClrT);
    win.clearInterval = disguise(win, clrI, nClrI);
    ticks.add(() => {
      if (!timers.size || !realHidden()) return;
      const t = now();
      for (const [id, x] of [...timers]) if (t >= x.next) fire(id, true);
    });

    // The clock follows the tab's real visibility (seen here before the page's listeners are cut off).
    setHidden(realHidden());
    win.addEventListener('visibilitychange', () => setHidden(realHidden()), true);

    const block = e => e.stopImmediatePropagation();

    win.addEventListener('visibilitychange', block, true);

    // Block window-level blur/focus only, so form fields still work.
    for (const ev of ['blur', 'focus']) {
      win.addEventListener(ev, e => { if (e.target === win || e.target === win.document) block(e); }, true);
    }

    // Hide the mouse leaving or re-entering the window. Moves between elements still fire,
    // so menus and hovers work. Touch is left alone because it always has no relatedTarget.
    const outside = e => e.relatedTarget === null && e.pointerType !== 'touch';
    // Not on YouTube: its player keeps the controls up from a button's mouseover until its mouseout,
    // so a hidden mouseout left the bar on screen for good in fullscreen.
    const youtube = /(^|\.)youtube(-nocookie)?\.com$/.test(win.location.hostname || location.hostname);
    if (!youtube) {
      for (const ev of ['mouseout', 'mouseleave', 'pointerout', 'pointerleave', 'mouseover', 'mouseenter', 'pointerover', 'pointerenter']) {
        win.addEventListener(ev, e => { if (outside(e)) block(e); }, true);
      }
    }
  };

  patch(window);
})();

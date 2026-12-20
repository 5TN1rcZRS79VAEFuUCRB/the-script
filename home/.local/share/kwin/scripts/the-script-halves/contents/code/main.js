// Two windows side by side, as Mango did it. Put a window on the left or right half (drag its title bar
// to that edge, or Meta+Left/Right) and the window used before it takes the other half. Drag it back off
// the edge and both fill the screen again. Windows that were floating stay floating.

var recent = [];      // normal windows, last used first
var partner = {};     // window id -> the window on the other half
var wasPlaced = {};   // window id -> it filled the screen or a half when the drag began
var busy = false;

function key(w) { return String(w.internalId); }

function half(w) {    // "left", "right" or ""
	var a = workspace.clientArea(KWin.MaximizeArea, w), g = w.frameGeometry;
	if (!w.tile || g.height < a.height - 2 || g.width > a.width - 50) return "";
	return Math.abs(g.x - a.x) <= 2 ? "left" : Math.abs(g.x + g.width - a.x - a.width) <= 2 ? "right" : "";
}

function full(w) {
	var a = workspace.clientArea(KWin.MaximizeArea, w), g = w.frameGeometry;
	return g.width >= a.width - 2 && g.height >= a.height - 2;
}

function usable(w) { return w && !w.deleted && w.normalWindow && !w.minimized && !w.fullScreen; }

function pair(w, side) {
	var other = null;
	for (var i = 0; i < recent.length && !other; i++) {
		var r = recent[i];
		if (r !== w && usable(r) && r.output === w.output && r.maximizable && (full(r) || half(r))) other = r;
	}
	if (!other) return;
	busy = true;
	workspace.activeWindow = other;
	if (side === "left") workspace.slotWindowQuickTileRight(); else workspace.slotWindowQuickTileLeft();
	workspace.activeWindow = w;
	busy = false;
	partner[key(w)] = other;
	partner[key(other)] = w;
}

function part(w) {    // w left its half: its partner fills the screen again
	var other = partner[key(w)];
	if (!other) return;
	delete partner[key(w)];
	delete partner[key(other)];
	if (usable(other) && half(other)) other.setMaximize(true, true);
}

function settle(w) {
	if (busy || !usable(w)) return;
	var side = half(w);
	if (!side) part(w);
	else if (!partner[key(w)]) pair(w, side);
}

function watch(w) {
	if (!w.normalWindow) return;
	if (recent.indexOf(w) < 0) recent.push(w);
	w.interactiveMoveResizeStarted.connect(function () { wasPlaced[key(w)] = w.move && (full(w) || half(w) !== ""); });
	w.interactiveMoveResizeFinished.connect(function () {
		var placed = wasPlaced[key(w)];
		delete wasPlaced[key(w)];
		if (placed && usable(w) && !w.tile && !full(w)) w.setMaximize(true, true);
		settle(w);
	});
	// Meta+Left and the like; a drag is settled when the button is let go.
	w.tileChanged.connect(function () { if (!w.move && !w.resize && w.active) settle(w); });
}

workspace.windowList().forEach(watch);
workspace.windowAdded.connect(watch);
workspace.windowActivated.connect(function (w) {
	if (busy || !w || !w.normalWindow) return;
	recent = [w].concat(recent.filter(function (r) { return r !== w; }));
});
workspace.windowRemoved.connect(function (w) {
	recent = recent.filter(function (r) { return r !== w; });
	part(w);
});

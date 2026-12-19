// rMPaprika: the Paprika pantry, grocery lists and recipes on the reMarkable, as an AppLoad app or from the sidebar
// entry of rmpaprika-sidebar-3.29.qmd.
//
// The app holds no data and no rules. It draws what the server sends (rmfakecloud-rs, its Paprika integration:
// GitHub MaymiPR/rmfakecloud-rs)
// (GET /api/state), sends each change back (POST /api/toggle, /api/move, /api/remove, /api/add,
// /api/edit, /api/delete) and keeps one request open so that changes made on a phone show up by themselves
// (long polling: GET /api/state?version=V&wait=25). The recipes are read only: GET /api/recipes (a view, search and
// sort), /api/recipe/<uid> and /api/photo/<uid>; crossing off and highlighting go to POST /api/recipe/mark and stay
// on the server. Cooking: a step's durations start timers (GET /api/timers, POST /api/timers/add, start, pause,
// remove), which the server keeps; the countdown and the alert run here.
//
// The address and token are read from /home/root/.config/rmpaprika/config.qml (see
// config.example.qml). The three choices on the settings screen are kept in settings.conf
// next to it, when the reMarkable's Qt offers a settings store; otherwise they last until the
// app closes and config.qml decides what it starts with.
// Made for e-ink: no animations; long lists are split into pages unless scrolling is chosen.
import QtQuick 2.15

Rectangle {
    id: root
    anchors.fill: parent
    color: "white"

    signal close
    // Called before the app is unloaded (by AppLoad, or by the sidebar entry when the app closes) and when it is
    // destroyed: no timer fires and no request answers into an app that is gone.
    function unloading() {
        if (!alive) return;
        alive = false;
        if (awakeHeld) holdAwake(0);                 // the hold ends now, not 3 minutes after the app is gone
        again.stop(); retry.stop(); forget.stop(); photoSoon.stop(); photoDraw.stop();
        if (keepSoon.running) { keepSoon.stop(); keepSoon.triggered(); }   // the lists as they are now, for next time
        var open = requests;
        requests = [];
        for (var i = 0; i < open.length; i++) { try { open[i].abort(); } catch (e) {} }
        pollXhr = null;
    }
    Component.onDestruction: unloading()

    // ---------- settings and state ----------
    readonly property string configPath: "file:///home/root/.config/rmpaprika/config.qml"
    readonly property real u: width / 954            // one unit = one pixel on the Paper Pro Move
    readonly property string appVersion: "1.0.0"     // written by scripts/bump_version.py
    property var config: null
    property bool alive: true
    // timings in the journal ("rMPaprika: timing ..."): how long the app takes to show what was asked for
    readonly property real bornAt: Date.now()
    property var stamped: ({})
    function stamp(what, since) {
        var now = Date.now();
        console.log("rMPaprika: timing " + what + " at " + now + ": " + (now - (since || bornAt)) + " ms" + (since ? "" : " after the app was made"));
    }
    function stampOnce(what) { if (stamped[what]) return; stamped[what] = true; stamp(what); }
    property var pollXhr: null
    // The pictures of the buttons and the logo: files beside this one, or, in the sidebar build, held here as data
    // addresses so that the app is one text file (build.sh fills the next line; keep it on one line).
    property var inlineIcons: ({})
    function iconUrl(name) { return inlineIcons[name] || ("icons/" + name + ".png"); }
    // The logo in the header: docs/branding/rmpaprika-mark.svg with its viewBox cropped to the drawing (63 by 87).
    readonly property string logoSvg: "data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjE2LjUgNC41IDYzIDg3IiB3aWR0aD0iNjMiIGhlaWdodD0iODciIGZpbGw9Im5vbmUiIHJvbGU9ImltZyIgYXJpYS1sYWJlbD0ick1QYXByaWthIj48dGl0bGU+ck1QYXByaWthPC90aXRsZT48cmVjdCB4PSIxOSIgeT0iNyIgd2lkdGg9IjU4IiBoZWlnaHQ9IjgyIiByeD0iMTEiIHN0cm9rZT0iIzE2MTYxQSIgc3Ryb2tlLXdpZHRoPSI1Ii8+PHBhdGggZD0iTTQwIDQxIEMzNCA0NSAzMyA1NSAzOCA2MyBDNDMgNzAuNSA1MiA3NCA2Mi41IDczIEM1NyA2OCA1NC41IDYyIDU0LjUgNTQgQzU0LjUgNDYuNSA1Mi41IDQxIDQ3LjUgMzkuNSBDNDQuNSAzOC42IDQyIDM5LjUgNDAgNDEgWiIgZmlsbD0iIzE2MTYxQSIgc3Ryb2tlPSIjMTYxNjFBIiBzdHJva2Utd2lkdGg9IjMiIHN0cm9rZS1saW5lam9pbj0icm91bmQiLz48cGF0aCBkPSJNNDQuNSAzOC41IEM0NCAzMy41IDQ2IDI5LjUgNTEgMjcuNSIgc3Ryb2tlPSIjMTYxNjFBIiBzdHJva2Utd2lkdGg9IjUiIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIvPjxwYXRoIGQ9Ik00MC41IDUwIEM0MCA1NSA0MiA2MCA0NS41IDYzLjUiIHN0cm9rZT0iI0ZGRkZGRiIgc3Ryb2tlLXdpZHRoPSIyLjQiIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIvPjwvc3ZnPg=="
    property var requests: []                        // every request on its way, so that unloading can stop them

    property var sections: []                        // as sent by the server
    property string version: ""
    property string currentKey: "pantry"             // which tab is open
    property int page: 0
    property string problem: ""                      // shown in the header when not empty
    property bool sending: false
    property real pausedUntil: 0
    property bool typing: false                      // the keyboard is open: adding items, or editing one
    property string typed: ""
    property bool shift: false
    property bool symbols: false
    property bool tickedLast: false                  // false: a ticked item stays where it is
    property bool scrolling: false                   // false: long lists are split into pages
    property bool awakeTimers: true                  // true: the screen stays on while a timer runs (with the mod)
    property bool choosing: false                    // the settings screen is open
    property var outbox: []                          // changes not yet confirmed by the server, oldest first
    property bool busy: false                        // one of them is on its way
    property bool offline: false
    property var editing: null                       // { uid } while the keyboard edits an existing item
    property var recEdit: null                       // { field, i, label } while the keyboard edits a recipe's text
    property bool editOpen: false                    // the recipe's Edit sheet
    property bool editBusy: false                    // an edit is on its way to Paprika
    property string field: "name"                    // which box the keys type into: "name" or "qty"
    property string typedQty: ""
    property bool confirmDelete: false
    property var store: null                         // keeps the three choices between launches, if available
    property bool confirmRemove: false               // "Remove" was tapped once; a second tap deletes
    property bool checking: false                    // a "check Paprika now" request is on its way
    property var shooter: null                       // rm-shot's message broker, only when config.qml sets debugShots
    property bool refused: false                     // the server refused the token: asked again only once a minute

    // the recipes, read only: what the server sends for the chosen view, search and sort
    property bool hasRecipes: false                  // the server reads recipes (an older one does not)
    property var recipesVersion: 0                   // moves when the server's recipes change
    readonly property bool recipesMode: currentKey === "recipes"
    property var library: null
    property int libAsked: 0                         // only the answer to the newest question is shown
    property string libView: "all"                   // all, recent, top, favorites, uncategorized, category:<uid>
    property string libSort: ""                      // empty: the view's own order
    property string libQuery: ""
    property string libCookbook: ""
    property int libPage: 0
    property bool menuOpen: false                    // the side menu of views, categories and sort
    property bool searching: false                   // the keyboard types into the search box
    property var scaleOf: ({})                       // each recipe's scale and units while the app is open
    property bool scaleOpen: false                   // the Scale & Convert sheet
    property bool scaleTyping: false                 // the keyboard types a scale
    property var groc: null                          // the "add to groceries" sheet: {list, lists, items, pick, page, newList}
    property bool grocMenu: false                    // the sheet's list of lists is open
    property string grocNote: ""                     // what the last add did, shown under the recipe's buttons
    property var recipe: null                        // the open recipe
    property string recipeTab: "ingredients"         // or "directions"
    property bool showDescription: true
    property int recipePage: 0
    property var photos: ({})                        // "uid/size" to a data address
    property var photoAsked: ({})

    // cooking: the steps one at a time, and timers. A timer is an end time: its text changes only when the coarse
    // remaining time it shows changes, so the screen is redrawn rarely.
    property bool hasTimers: false                   // the server keeps timers (an older one does not)
    property var timersVersion: 0
    property var timers: []                          // the server's, each with endAt: when it ends by this clock
    property int cookStep: -1                        // the step cook mode is on (an index of recipe.steps); -1: off
    // the current step's row: the page follows where it is, also after the rows above it change height (the step
    // left behind loses its "Uses" line), so the step is never cut off at the top
    property Item cookItem: null
    readonly property real cookTop: cookItem ? cookItem.y : 0
    property var offer: null                         // a tapped duration: the card that starts a timer from it
    property bool timersOpen: false                  // the sheet of all timers
    property var alerting: null                      // the timer whose end is being shown
    property var alerted: ({})                       // timers already shown as done
    property int flashes: 0
    property real clock: Date.now()                  // moves only when a timer's text must change
    readonly property bool cooking: cookStep >= 0 && !!recipe
    // the timers strip has its own row at the bottom whenever the server keeps timers, so nothing above it moves when a
    // timer starts or ends
    readonly property real stripH: (hasTimers && !typing && !timersOpen) ? 72 * u : 0
    // reading a recipe (not cooking), the timers sit in the bar of its page turner instead, so the bar stays flush
    // with the bottom and in one place whether timers run or not
    readonly property bool timersInFooter: !!recipe && !cooking && !editOpen && !scaleOpen

    readonly property var section: {
        if (recipesMode) return null;
        for (var i = 0; i < sections.length; i++)
            if (sections[i].key === currentKey) return sections[i];
        return sections.length ? sections[0] : null;
    }
    readonly property var rows: {                    // the open tab as one flat list of rows
        var out = [];
        if (!section) return out;
        for (var g = 0; g < section.groups.length; g++) {
            var group = section.groups[g];
            if (group.name) out.push({ kind: "group", text: group.name });
            var items = group.items.slice();
            items.sort(function (a, b) {
                if (root.tickedLast && !!a.checked !== !!b.checked) return a.checked ? 1 : -1;
                return a.text.toLowerCase().localeCompare(b.text.toLowerCase());
            });
            for (var i = 0; i < items.length; i++) {
                var it = items[i];
                out.push({ kind: "item", uid: it.uid,
                           text: it.text, detail: it.detail || "", dim: !!it.dim, checked: !!it.checked });
            }
        }
        return out;
    }
    readonly property int rowsPerPage: Math.max(2, Math.floor(listArea.height / (96 * u)))
    readonly property var pages: {                   // an aisle name never ends a page
        var out = [], cur = [];
        for (var i = 0; i < rows.length; i++) {
            cur.push(rows[i]);
            if (cur.length < rowsPerPage) continue;
            if (cur[cur.length - 1].kind === "group") { var last = cur.pop(); out.push(cur); cur = [last]; }
            else { out.push(cur); cur = []; }
        }
        if (cur.length) out.push(cur);
        return out;
    }
    readonly property int pageCount: Math.max(1, pages.length)
    readonly property var shownRows: scrolling ? rows : (pages[page] || [])
    onPageCountChanged: if (page >= pageCount) page = pageCount - 1

    readonly property string statusLine: {
        if (offline && outbox.length)
            return "Offline: " + outbox.length + (outbox.length === 1 ? " change" : " changes") + " waiting";
        if (problem) return problem;
        if (pausedUntil * 1000 > Date.now()) {
            var d = new Date(pausedUntil * 1000);
            return "Paprika asked for a pause until " + Qt.formatTime(d, "hh:mm");
        }
        if (checking) return "Checking Paprika...";
        return sending ? "Sending to Paprika..." : "";
    }

    // ---------- talking to the server ----------
    function take(state) {
        if (!state || !state.sections) return;
        sections = state.sections;
        version = state.version || "";
        sending = !!state.sending;
        pausedUntil = state.paprika_paused_until || 0;
        var found = false;
        for (var i = 0; i < sections.length; i++) if (sections[i].key === currentKey) found = true;
        // only /api/state says whether the server has recipes and timers; the answers to the app's own requests
        // (a tick, an add, a refresh) carry the lists alone, so a missing key leaves the tabs as they are
        if (state.recipes !== undefined) {
            hasRecipes = !!state.recipes;
            stampOnce(hasRecipes ? "lists and the Recipes tab shown" : "lists shown");
            keepSoon.kept = state; keepSoon.restart();
        }
        if (state.timers !== undefined) hasTimers = !!state.timers;
        if (state.timers && state.timers.version !== timersVersion) { timersVersion = state.timers.version; loadTimers(); }
        if (recipesMode && hasRecipes) found = true;
        if (!found && sections.length) { currentKey = sections[0].key; page = 0; }
        if (state.recipes && state.recipes.version !== recipesVersion) {
            var first = !recipesVersion;
            recipesVersion = state.recipes.version;
            if (!first && library) {                 // something changed: read again what is shown
                photos = ({}); photoAsked = ({});
                loadLibrary();
                if (recipe) openRecipe(recipe.uid, true);
            }
        }
    }

    function call(method, path, body, seconds, done) {
        if (!alive) return null;
        var xhr = new XMLHttpRequest();
        var finished = false;
        var guard = guardTimer.createObject(root);
        guard.interval = seconds * 1000;
        function settle() {
            finished = true;
            guard.stop();
            guard.destroy();
            var at = requests.indexOf(xhr);
            if (at >= 0) { var rest = requests.slice(); rest.splice(at, 1); requests = rest; }
        }
        guard.triggered.connect(function () {
            if (finished) return;
            settle();
            xhr.abort();
            if (alive) done(0, null);
        });
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || finished) return;
            settle();
            if (!alive) return;
            var data = null;
            try { data = JSON.parse(xhr.responseText); } catch (e) {}
            done(xhr.status, data);
        };
        xhr.open(method, config.url + path);
        xhr.setRequestHeader("Authorization", "Bearer " + config.token);
        if (body) xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(body ? JSON.stringify(body) : undefined);
        guard.start();
        requests = requests.concat([xhr]);
        return xhr;
    }

    function explain(status, data) {
        if (status === 401) return "This tablet's Paprika link was refused: reinstall from the cloud's page.";
        if (status === 0) return "Cannot reach the server. Trying again...";
        return (data && data.error) ? data.error : "The server answered with error " + status;
    }

    function poll() {
        if (!alive) return;
        var path = "/api/state" + (version ? "?version=" + encodeURIComponent(version) + "&wait=25" : "");
        pollXhr = call("GET", path, null, 40, function (status, data) {
            pollXhr = null;
            if (!alive) return;
            if (status === 200) {
                offline = false;
                refused = false;
                problem = "";
                if (!outbox.length) take(data);
                poll();
                pump();
            } else {
                if (status === 0) offline = true;
                // a refused token: config.qml may hold a newer one, so it is read again and tried at once
                if (status === 401 && reloadConfig()) { poll(); return; }
                refused = status === 401;
                problem = explain(status, data);
                again.interval = refused ? 60000 : 5000;
                again.start();
            }
        });
    }
    Timer { id: again; interval: 5000; repeat: false; onTriggered: root.poll() }
    Component { id: guardTimer; Timer { repeat: false } }
    // config.qml read again, past Qt's cache of the file: true when it holds another address or token
    function reloadConfig() {
        var component = Qt.createComponent(configPath + "?read=" + Date.now());
        if (component.status !== Component.Ready) return false;
        var fresh = component.createObject(root);
        if (!fresh || !fresh.url || !fresh.token || (fresh.url === config.url && fresh.token === config.token)) {
            if (fresh) fresh.destroy();
            return false;
        }
        var old = config;
        config = fresh;
        old.destroy();
        return true;
    }

    // Every change goes through the outbox, one at a time and in order. If the server cannot be
    // reached, the change stays there and is sent when the connection is back.
    function post(path, body) {
        var copy = outbox.slice();
        copy.push({ path: path, body: body });
        outbox = copy;
        pump();
    }
    function pump() {
        if (busy || !outbox.length || !config) return;
        busy = true;
        var op = outbox[0];
        call("POST", op.path, op.body, 30, function (status, data) {
            busy = false;
            if (status === 0) { offline = true; retry.restart(); return; }
            offline = false;
            outbox = outbox.slice(1);
            if (status === 200 && data && data.state) { problem = ""; if (!outbox.length) take(data.state); }
            else { problem = explain(status, data); if (!outbox.length) refresh(); }
            pump();
        });
    }
    Timer { id: retry; interval: 5000; repeat: false; onTriggered: root.pump() }
    function refresh() {                             // after a failed change: show what the server really has
        call("GET", "/api/state", null, 20, function (status, data) { if (status === 200) take(data); });
    }

    function openStore() {                           // Qt's settings store, under whichever name this Qt has
        var file = "/home/root/.config/rmpaprika/settings.conf";
        var tries = ['import QtCore; Settings { location: "file://' + file + '" }',
                     'import Qt.labs.settings 1.0; Settings { fileName: "' + file + '" }'];
        for (var i = 0; i < tries.length && !store; i++) {
            try { store = Qt.createQmlObject(tries[i], root); } catch (e) { store = null; }
        }
        if (!store) return;
        var a = store.value("tickedLast"), b = store.value("scrolling"), c = store.value("awakeTimers");
        if (a !== undefined) tickedLast = (a === true || a === "true");
        if (b !== undefined) scrolling = (b === true || b === "true");
        if (c !== undefined) awakeTimers = (c === true || c === "true");
    }
    // the tablet's copies, in the settings store: what was shown last, so the app shows it at once next time
    function recall(kind, key) {
        if (!store) return null;
        try { var all = JSON.parse(store.value("cache/" + kind) || "{}"); return all[key] ? all[key].data : null; } catch (e) { return null; }
    }
    function remember(kind, key, data, most) {       // the newest `most` answers of a kind are kept
        if (!store) return;
        var all;
        try { all = JSON.parse(store.value("cache/" + kind) || "{}"); } catch (e) { all = {}; }
        all[key] = { at: Date.now(), data: data };
        var keys = Object.keys(all).sort(function (a, b) { return all[b].at - all[a].at; });
        for (var i = most; i < keys.length; i++) delete all[keys[i]];
        store.setValue("cache/" + kind, JSON.stringify(all));
    }
    Timer { id: keepSoon; interval: 3000; repeat: false; property var kept: null
            onTriggered: if (root.store && kept) root.store.setValue("cache/state", JSON.stringify(kept)) }
    function showKept() {                            // the lists as last seen; the first answer replaces them
        if (!store) return;
        var state;
        try { state = JSON.parse(store.value("cache/state") || "null"); } catch (e) { return; }
        if (!state || !state.sections) return;
        sections = state.sections;
        hasRecipes = !!state.recipes;
        if (sections.length) currentKey = sections[0].key;
        stampOnce("lists and the Recipes tab shown from the tablet's copy");
    }
    function choose(name, value) {
        if (name === "tickedLast") tickedLast = value; else if (name === "awakeTimers") awakeTimers = value; else scrolling = value;
        page = 0;
        if (store) store.setValue(name, value);
    }

    function checkNow() {                            // ask Paprika now instead of at the next regular check
        if (checking || !config) return;
        checking = true;
        call("POST", "/api/refresh", {}, 30, function (status, data) {
            checking = false;
            if (status === 200 && data && data.state) { problem = ""; take(data.state); }
            else if (status !== 404) problem = explain(status, data);   // 404: an older server without this
        });
    }

    function flip(uid) {                             // show the tap at once; the server's answer follows
        var copy = JSON.parse(JSON.stringify(sections));
        for (var s = 0; s < copy.length; s++) {
            if (copy[s].key !== currentKey) continue;
            for (var g = 0; g < copy[s].groups.length; g++)
                for (var i = 0; i < copy[s].groups[g].items.length; i++) {
                    var it = copy[s].groups[g].items[i];
                    if (it.uid !== uid) continue;
                    if (copy[s].kind === "pantry") it.dim = !it.dim; else it.checked = !it.checked;
                }
        }
        sections = copy;
    }
    function toggle(uid) {                           // "value" says what the tick should become, so a
        var now = false;                             // request that is sent twice does no harm
        for (var i = 0; i < rows.length; i++)
            if (rows[i].uid === uid) now = rows[i].dim || rows[i].checked;
        flip(uid);
        post("/api/toggle", { section: currentKey, uid: uid, value: !now });
    }
    function move() { post("/api/move", { from: currentKey }); }
    function remove() {                              // two taps: the first one only asks
        if (!confirmRemove) { confirmRemove = true; forget.restart(); return; }
        confirmRemove = false;
        post("/api/remove", { from: currentKey });
    }
    Timer { id: forget; interval: 5000; repeat: false
            onTriggered: { root.confirmRemove = false; root.confirmDelete = false; } }
    onCurrentKeyChanged: {
        // currentKey itself, not recipesMode: a binding on currentKey may not have caught up when this runs, and
        // then the first tap on Recipes started no load and the library stayed empty
        var toRecipes = currentKey === "recipes";
        confirmRemove = false; menuOpen = false;
        if (toRecipes || searching) closeKeyboard();
        if (toRecipes && !library) loadLibrary();
    }
    function closeKeyboard() {
        typing = false; typed = ""; typedQty = ""; field = "name"; editing = null; caret = -1
        shift = false; symbols = false; confirmDelete = false; searching = false; scaleTyping = false; recEdit = null
    }
    // where the keys type in `typed`: -1 (or past its end) is the end; a tap in the edit box moves it
    property int caret: -1
    readonly property int caretAt: caret < 0 || caret > typed.length ? typed.length : caret
    function press(ch) {
        if (field === "qty") typedQty += ch;
        else { var at = caretAt; typed = typed.slice(0, at) + ch + typed.slice(at); caret = at + ch.length; }
        shift = false;
        if (searching) searchSoon.restart();
    }
    // Enter: a new line in the notes; elsewhere what the keyboard's main button does
    function enter() {
        if (recEdit && recEdit.field === "notes") { press("\n"); return; }
        if (recEdit) saveRecEdit();
        else if (editing) saveEdit();
        else if (scaleTyping) applyTypedScale();
        else if (searching) { search(); closeKeyboard(); }
        else addTyped();
    }
    function backspace() {
        if (field === "qty") typedQty = typedQty.slice(0, -1);
        else { var at = caretAt; if (at > 0) { typed = typed.slice(0, at - 1) + typed.slice(at); caret = at - 1; } }
        if (searching) searchSoon.restart();
    }
    function openAdd() {                             // a tap on the add box above the list
        if (typing && !editing) return;
        closeKeyboard();
        typing = true;
    }
    function addTyped() {                            // the box stays open for the next item; Done closes it
        var name = typed.trim();
        typed = ""; shift = false;
        if (name) post("/api/add", { list: currentKey, name: name });
    }
    function openEdit(row) {                         // long press on an item
        closeKeyboard();
        editing = { uid: row.uid };
        typed = row.text;
        typedQty = row.detail;
        typing = true;
    }
    function saveEdit() {
        var body = { section: currentKey, uid: editing.uid };
        if (typed.trim()) body.name = typed.trim();
        if (currentKey === "pantry") body.quantity = typedQty.trim();
        closeKeyboard();
        post("/api/edit", body);
    }
    function deleteEdited() {                        // two taps, like Remove
        if (!confirmDelete) { confirmDelete = true; forget.restart(); return; }
        var body = { section: currentKey, uid: editing.uid };
        closeKeyboard();
        post("/api/delete", body);
    }
    function tabLabel(sec) {                         // a list shows how many items are still to buy
        if (sec.kind !== "list") return sec.title;
        var n = 0;
        for (var g = 0; g < sec.groups.length; g++)
            for (var i = 0; i < sec.groups[g].items.length; i++) {
                var it = sec.groups[g].items[i];
                if (!it.checked) n++;
            }
        return n ? sec.title + "  " + n : sec.title;
    }

    // ---------- testing: a picture of each screen (debugShots in config.qml) ----------
    // rm-shot is a xovi extension that saves the screen when asked through xovi's message broker. It is made here
    // only when asked for, and a reMarkable without it leaves the app as it is.
    function startShots() {
        var tries = ["import net.asivery.XoviMessageBroker; XoviMessageBroker {}",
                     "import net.asivery.XoviMessageBroker 1.0; XoviMessageBroker {}"];
        for (var i = 0; i < tries.length && !shooter; i++) {
            try { shooter = Qt.createQmlObject(tries[i], root); } catch (e) { shooter = null; }
        }
        console.log("rMPaprika: debugShots " + (shooter ? "on" : "unavailable (no rm-shot broker)"));
        if (shooter) shotSoon.restart();
    }
    readonly property string screenKey: [currentKey, page, recipe ? recipe.uid : "", recipeTab, recipePage, libView, libPage,
                                      menuOpen, choosing, typing, !!problem, cookStep, timersOpen, !!offer, !!alerting, scaleOpen, scaleNow.scale, scaleNow.units, editOpen, recEdit ? recEdit.field : "", !!groc, groc ? groc.page + "/" + groc.list + (groc.newList ? "/new" : "") : "", grocMenu].join("|")
    onScreenKeyChanged: if (shooter) shotSoon.restart()
    Timer { id: shotSoon; interval: 400; repeat: false; onTriggered: root.shoot() }
    function shoot() {
        var said = "";
        try { said = shooter.sendSimpleSignal("takeScreenshot", "/home/root/screenshots,1200"); } catch (e) { said = String(e); }
        console.log("rMPaprika: screenshot of " + screenKey + ": " + said);
    }

    // ---------- the recipes ----------
    function loadLibrary() {
        if (!config) return;
        var asked = ++libAsked;
        var q = "?view=" + encodeURIComponent(libView) + "&sort=" + encodeURIComponent(libSort)
              + "&q=" + encodeURIComponent(libQuery) + "&cookbook=" + encodeURIComponent(libCookbook);
        var kept = recall("library", q);
        if (kept && !library) { library = kept; stampOnce("recipe library shown from the tablet's copy"); }
        call("GET", "/api/recipes" + q, null, 20, function (status, data) {
            if (asked !== libAsked) return;
            if (status === 200 && data && data.recipes) {
                library = data;
                stampOnce("recipe library shown");
                if (recipesTapped) { stamp("recipe library shown after the Recipes tab", recipesTapped); recipesTapped = 0; }
                if (libPage >= libPageCount) libPage = libPageCount - 1;
                photosLater(libShown, "s");
                remember("library", q, data, 4);
            } else problem = explain(status, data);
        });
    }
    // photos come after the text: asked for a moment later, so the page is drawn first
    property var photoQueue: []
    function photosLater(list, size) { photoQueue = photoQueue.concat([[list, size]]); photoSoon.restart(); }
    Timer { id: photoSoon; interval: 250; repeat: false
            onTriggered: { var q = root.photoQueue; root.photoQueue = []; for (var i = 0; i < q.length; i++) root.fetchPhotos(q[i][0], q[i][1]); } }
    // photos that arrived, drawn together: one redraw of the page instead of one for each photo
    property var photoArrived: ({})
    property real photoFirstAsked: 0
    property real recipesTapped: 0                   // for the timing line: when the Recipes tab was tapped
    function photoIn(key, data) {
        photoArrived[key] = data;
        photoDraw.restart();
    }
    Timer { id: photoDraw; interval: 120; repeat: false
            onTriggered: {
                var copy = Object.assign({}, root.photos), n = 0;
                for (var k in root.photoArrived) { copy[k] = root.photoArrived[k]; n++; }
                root.photoArrived = ({});
                root.photos = copy;
                if (root.photoFirstAsked) root.stamp(n + " photo(s) shown", root.photoFirstAsked);
                root.photoFirstAsked = 0;
            } }
    function fetchPhotos(list, size) {               // the photos of what is on the page, each asked for once
        var asked = photoAsked;
        if (Object.keys(asked).length > 120) { photos = ({}); asked = ({}); }
        for (var i = 0; i < list.length; i++) {
            if (!list[i].photo) continue;
            var key = list[i].uid + "/" + size;
            if (asked[key]) continue;
            asked[key] = true;
            if (!photoFirstAsked) photoFirstAsked = Date.now();
            (function (key, uid) {
                call("GET", "/api/photo/" + encodeURIComponent(uid) + "?size=" + size, null, 30, function (status, data) {
                    if (status === 200 && data && data.data) photoIn(key, data.data);
                });
            })(key, list[i].uid);
        }
        photoAsked = asked;
    }
    function chooseView(key) { libView = key; libSort = ""; libPage = 0; menuOpen = false; loadLibrary(); }
    function chooseSort(key) { libSort = key; libPage = 0; menuOpen = false; loadLibrary(); }
    function chooseCookbook(uid) { libCookbook = uid; libPage = 0; menuOpen = false; loadLibrary(); }
    function openSearch() { closeKeyboard(); menuOpen = false; searching = true; typed = libQuery; typing = true; }
    function search() { searchSoon.stop(); if (typed.trim() === libQuery) return; libQuery = typed.trim(); libPage = 0; loadLibrary(); }
    Timer { id: searchSoon; interval: 700; repeat: false; onTriggered: root.search() }
    function clearSearch() { typed = ""; search(); }
    readonly property string effectiveSort: libSort || (libView === "recent" ? "recent" : libView === "top" ? "rating" : "name")
    readonly property string viewTitle: {
        var names = { all: "All Recipes", recent: "Most Recent", top: "Top Rated", favorites: "Favorites", uncategorized: "Uncategorized" };
        if (names[libView]) return names[libView];
        var cats = library ? library.categories : [];
        for (var i = 0; i < cats.length; i++) if ("category:" + cats[i].uid === libView) return cats[i].name;
        return "Recipes";
    }
    readonly property var libRecipes: library ? library.recipes : []
    readonly property int libPerPage: Math.max(2, Math.floor(libList.height / (136 * u)))
    readonly property int libPageCount: Math.max(1, Math.ceil(libRecipes.length / libPerPage))
    readonly property var libShown: libRecipes.slice(libPage * libPerPage, (libPage + 1) * libPerPage)
    onLibShownChanged: if (recipesMode) photosLater(libShown, "s")

    // scale and units: the server answers with the lines scaled and converted
    function recipeQuery(uid) {
        var sc = scaleOf[uid] || {};
        return "?scale=" + encodeURIComponent(sc.scale || "1") + "&units=" + encodeURIComponent(sc.units || "");
    }
    function setScale(scale, units) {
        if (!recipe) return;
        var copy = Object.assign({}, scaleOf);
        copy[recipe.uid] = { scale: scale, units: units };
        scaleOf = copy;
        openRecipe(recipe.uid, true);
    }
    readonly property var scaleNow: (recipe && scaleOf[recipe.uid]) || ({ scale: "1", units: "" })
    readonly property string scaleLabel: {
        if (!recipe) return "";
        var parts = [];
        if (recipe.scale && recipe.scale !== 1) parts.push(scaleNow.scale + " x");
        if (recipe.units) parts.push(recipe.units === "us" ? "US" : "Metric");
        return "Scale & Convert" + (parts.length ? ":  " + parts.join(", ") : "");
    }
    // ---------- add to groceries: the server says what the pantry and the list have; the chosen lines go onto a list
    function openGroceries(list) {
        if (!recipe) return;
        closeKeyboard(); scaleOpen = false;
        var uid = recipe.uid;
        call("GET", "/api/recipe/" + encodeURIComponent(uid) + "/groceries" + recipeQuery(uid) + "&list=" + encodeURIComponent(list || ""), null, 20, function (status, data) {
            if (!recipe || recipe.uid !== uid) return;
            if (status !== 200 || !data || !data.items) { problem = explain(status, data); return; }
            var pick = {};
            // a line crossed off in the recipe is done: it starts unticked, like one the pantry or the list has
            for (var i = 0; i < data.items.length; i++) pick[data.items[i].i] = data.items[i].pick && !crossed(data.items[i].i);
            groc = { uid: uid, list: data.list, lists: data.lists || [], items: data.items, pick: pick, page: 0 };
        });
    }
    function grocToggle(i) {
        var g = Object.assign({}, groc);
        g.pick = Object.assign({}, g.pick);
        g.pick[i] = !g.pick[i];
        groc = g;
    }
    function grocChoose(uid) { grocMenu = false; if (groc && (uid !== groc.list || groc.newList)) openGroceries(uid); }
    // a list named after the recipe, made by the server when it is added to; nothing on it yet, so only what the
    // pantry has or what was crossed off starts unticked
    function grocChooseNew() {
        grocMenu = false;
        if (!groc) return;
        var g = Object.assign({}, groc);
        g.newList = true;
        g.pick = {};
        for (var i = 0; i < g.items.length; i++) g.pick[g.items[i].i] = !g.items[i].pantry && !crossed(g.items[i].i);
        groc = g;
    }
    readonly property string grocListName: {
        if (!groc) return "";
        if (groc.newList) return recipe ? recipe.name : "";
        for (var i = 0; i < groc.lists.length; i++) if (groc.lists[i].uid === groc.list) return groc.lists[i].name;
        return "";
    }
    readonly property int grocCount: {
        if (!groc) return 0;
        var n = 0;
        for (var k in groc.pick) if (groc.pick[k]) n++;
        return n;
    }
    // the lines in aisle order, each aisle once as a heading
    readonly property var grocRows: {
        if (!groc) return [];
        var items = groc.items.slice().sort(function (a, b) {
            var x = (a.aisle || "~").toLowerCase(), y = (b.aisle || "~").toLowerCase();
            return x < y ? -1 : x > y ? 1 : a.i - b.i;
        });
        var out = [], last = null;
        for (var j = 0; j < items.length; j++) {
            var aisle = items[j].aisle || "Other";
            if (aisle !== last) { out.push({ heading: aisle }); last = aisle; }
            out.push(items[j]);
        }
        return out;
    }
    readonly property int grocPer: 9
    function addGroceries() {
        if (!groc || !recipe || !grocCount) return;
        var chosen = [];
        for (var k in groc.pick) if (groc.pick[k]) chosen.push(parseInt(k, 10));
        var sc = scaleOf[recipe.uid] || {};
        var body = { uid: recipe.uid, items: chosen, scale: sc.scale || "1", units: sc.units || "" };
        if (groc.newList) body.newList = true; else body.list = groc.list;
        post("/api/recipe/groceries", body);
        grocNote = chosen.length + (chosen.length === 1 ? " item" : " items") + " added to " + grocListName;
        groc = null;
    }

    // ---------- small edits: saved to Paprika at once by the server, which answers with the recipe
    function recipeEdit(field, value, i, was) {
        if (!recipe || editBusy) return;
        var uid = recipe.uid, sc = scaleOf[uid] || {};
        var body = { uid: uid, field: field, value: value, scale: sc.scale || "1", units: sc.units || "" };
        if (i !== undefined) { body.i = i; body.was = was; }   // the server leaves a line alone that changed since
        editBusy = true;
        call("POST", "/api/recipe/edit", body, 40, function (status, data) {
            editBusy = false;
            if (status === 200 && data && data.recipe) {
                problem = "";
                if (recipe && recipe.uid === uid) recipe = data.recipe;
                if (library) loadLibrary();
            } else problem = explain(status, data);
        });
    }
    readonly property bool asWritten: !recipe || ((!scaleOf[recipe.uid] || (scaleOf[recipe.uid].scale || "1") === "1") && !(scaleOf[recipe.uid] && scaleOf[recipe.uid].units))
    function openLineEdit(kind, i) {                 // long press on an ingredient or a step
        if (!recipe || cooking) return;
        if (!asWritten) { problem = "Set the scale to 1 and the units to As written to edit a line."; return; }
        closeKeyboard();
        var t;
        if (kind === "ingredient") { var g = recipe.ingredients[i]; t = g.line || ((g.qty ? g.qty + " " : "") + g.text); }
        else t = recipe.steps[i].text;
        recEdit = { field: kind, i: i, was: t, label: kind === "ingredient" ? "Ingredient line" : "Step" };
        typed = t; typing = true;
    }
    function openTextEdit(field, label, now) {       // notes and times, from the Edit sheet
        closeKeyboard();
        recEdit = { field: field, label: label, was: now || "" };
        typed = now || ""; typing = true;
    }
    function saveRecEdit() {
        var e = recEdit, t = typed.trim();
        if (!e) return;
        if ((e.field === "ingredient" || e.field === "step") && !t) return;   // removing takes its own button
        closeKeyboard();
        recipeEdit(e.field, t, e.i, e.was);
    }
    function removeLine() {                          // two taps, like Delete item
        if (!confirmDelete) { confirmDelete = true; forget.restart(); return; }
        var e = recEdit;
        closeKeyboard();
        recipeEdit(e.field, "", e.i, e.was);
    }
    function toggleCategory(uid) {
        var now = (recipe.categoryUids || []).slice(), at = now.indexOf(uid);
        if (at >= 0) now.splice(at, 1); else now.push(uid);
        recipeEdit("categories", now);
    }

    function openScaleTyping() { closeKeyboard(); scaleTyping = true; symbols = true; typed = ""; typing = true; }
    function applyTypedScale() {
        var t = typed.trim();
        closeKeyboard();
        if (t) setScale(t, scaleNow.units);
    }

    function openRecipe(uid, again) {
        var asked = Date.now(), query = uid + recipeQuery(uid);
        function show(data) {
            recipeTab = "ingredients"; recipePage = 0;
            showDescription = (data.description || "").length < 400;
            recipe = data;
        }
        // the tablet's copy shows at once; the server's answer then replaces it
        var kept = again ? null : recall("recipes", query);
        if (kept) { show(kept); stamp("recipe shown from the tablet's copy", asked); photosLater([kept], "l"); again = true; }
        call("GET", "/api/recipe/" + encodeURIComponent(uid) + recipeQuery(uid), null, 20, function (status, data) {
            if (status === 200 && data && data.uid) {
                remember("recipes", query, data, 8);
                if (!again) show(data);
                else if (!recipe || recipe.uid !== data.uid) return;   // another recipe was opened meanwhile
                else recipe = data;
                stamp(kept ? "recipe refreshed" : "recipe shown", asked);
                photosLater([data], "l");
            } else if (!again) problem = explain(status, data);
        });
    }
    function crossed(i) { return !!recipe && recipe.marks.crossed.indexOf(i) >= 0; }
    function mark(kind, i) {                         // shown at once; the server keeps it, Paprika never sees it
        var copy = JSON.parse(JSON.stringify(recipe));
        if (kind === "ingredient") {
            var at = copy.marks.crossed.indexOf(i);
            if (at >= 0) copy.marks.crossed.splice(at, 1); else copy.marks.crossed.push(i);
        } else copy.marks.step = copy.marks.step === i ? null : i;
        recipe = copy;
        var body = { uid: copy.uid };
        body[kind] = i;
        call("POST", "/api/recipe/mark", body, 20, function (status, data) {
            if (status === 200 && data && data.marks) {
                if (recipe && recipe.uid === body.uid) { var c = JSON.parse(JSON.stringify(recipe)); c.marks = data.marks; recipe = c; }
            } else { problem = explain(status, data); if (recipe) openRecipe(recipe.uid, true); }
        });
    }
    function esc(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>"); }
    function stars(n) { var t = ""; for (var i = 0; i < 5; i++) t += i < n ? "\u2605" : "\u2606"; return t; }
    // the rows of the open tab: ingredients, or the description, the steps, the notes and the nutrition
    readonly property var recipeRows: {
        var out = [];
        if (!recipe) return out;
        if (recipeTab === "ingredients") {
            if (recipe.ingredients.length) out.push({ kind: "scalebar", text: "" });
            for (var i = 0; i < recipe.ingredients.length; i++) {
                var g = recipe.ingredients[i];
                out.push({ kind: g.heading ? "heading" : "ingredient", i: i,
                           text: g.heading ? esc(g.text.toUpperCase()) : (g.qty ? "<b>" + esc(g.qty) + "</b> " : "") + esc(g.text) });
            }
            if (!out.length) out.push({ kind: "note", text: "No ingredients." });
            return out;
        }
        if (recipe.description) {
            out.push({ kind: "toggle", text: (showDescription ? "\u25BE " : "\u25B8 ") + "DESCRIPTION" });
            if (showDescription) out.push({ kind: "para", text: esc(recipe.description) });
        }
        if (recipe.steps.length) out.push({ kind: "heading", text: "DIRECTIONS" });
        var n = 0;
        for (var j = 0; j < recipe.steps.length; j++) {
            var st = recipe.steps[j];
            if (st.heading) out.push({ kind: "heading", text: esc(st.text.toUpperCase()) });
            else out.push({ kind: "step", i: j, n: ++n, text: stepText(st), uses: usesText(st) });
        }
        if (!recipe.steps.length) out.push({ kind: "note", text: "No directions." });
        if (recipe.notes) { out.push({ kind: "heading", text: "NOTES" }); out.push({ kind: "para", text: esc(recipe.notes) }); }
        if (recipe.nutrition) { out.push({ kind: "heading", text: "NUTRITION" }); out.push({ kind: "para", text: esc(recipe.nutrition) }); }
        return out;
    }
    onRecipeTabChanged: { recipePage = 0; if (recipeTab !== "ingredients") scaleOpen = false; }
    onRecipeChanged: {
        if (!recipe) { scaleOpen = false; editOpen = false; if (recEdit) closeKeyboard(); }
        if (!recipe || (groc && recipe.uid !== groc.uid)) { groc = null; grocNote = ""; }
        if (!groc) grocMenu = false;
        if (!recipe || (cookStep >= 0 && !(recipe.steps[cookStep] && !recipe.steps[cookStep].heading))) cookStep = -1;
    }

    // ---------- cooking ----------
    readonly property var cookSteps: {               // the indexes of the steps that are not headings
        var out = [];
        if (recipe) for (var i = 0; i < recipe.steps.length; i++) if (!recipe.steps[i].heading) out.push(i);
        return out;
    }
    // cooking starts at the step given, or at the first one
    function startCooking(at) {
        if (!cookSteps.length) return;
        recipeTab = "directions";
        cookStep = (at !== undefined && cookSteps.indexOf(at) >= 0) ? at : cookSteps[0];
    }
    // the highlighted step, as its number among the steps (1 for the first), or 0 when none is highlighted
    readonly property int litNumber: recipe && recipe.marks.step !== null && recipe.marks.step !== undefined
                                     ? cookSteps.indexOf(recipe.marks.step) + 1 : 0
    function cookMove(by) {
        var at = cookSteps.indexOf(cookStep) + by;
        if (at >= 0 && at < cookSteps.length) cookStep = cookSteps[at];
    }
    onCookStepChanged: { if (cookStep >= 0) { scaleOpen = false; groc = null; } Qt.callLater(placeCookStep); }
    function placeCookStep() {                       // turn the page so that the current step is near its top
        cookItem = null;
        for (var k = 0; k < recipeRows.length; k++) {
            if (recipeRows[k].kind === "step" && recipeRows[k].i === cookStep) {
                var item = recipeRepeater.itemAt(k);
                cookItem = item;
                return;
            }
        }
    }
    function stepText(st) {                          // a step with its durations as links, when timers can be made
        if (!st.pieces || !hasTimers) return esc(st.text);
        var t = "";
        for (var k = 0; k < st.pieces.length; k++) {
            var piece = st.pieces[k];
            t += piece.seconds ? "<a href=\"" + k + "\">" + esc(piece.text) + "</a>" : esc(piece.text);
        }
        return t;
    }
    function usesText(st) {
        if (!st.uses || !st.uses.length) return "";
        var names = [];
        for (var k = 0; k < st.uses.length; k++) {
            var g = recipe.ingredients[st.uses[k]];
            if (g) names.push((g.qty ? g.qty + " " : "") + g.text);
        }
        return "Uses: " + names.join("; ");
    }
    function offerTimer(stepIndex, pieceIndex) {
        var st = recipe.steps[stepIndex], piece = st.pieces[pieceIndex];
        offer = { seconds: piece.seconds, upto: piece.upto, recipe: recipe.uid,
                  step: stepIndex, name: recipe.name + ", step " + (cookSteps.indexOf(stepIndex) + 1) };
    }

    // ---------- timers ----------
    function loadTimers() {
        call("GET", "/api/timers", null, 20, function (status, data) { if (status === 200 && data && data.timers) takeTimers(data); });
    }
    function takeTimers(data) {
        var t = Date.now(), out = [];
        for (var i = 0; i < data.timers.length; i++) {
            var x = data.timers[i];
            out.push({ id: x.id, name: x.name, recipe: x.recipe, step: x.step, seconds: x.seconds, running: x.running,
                       left: x.left, endAt: x.running ? t + x.left : 0 });
        }
        timers = out;
        retick();
    }
    function timerChange(what, body, then) {
        call("POST", "/api/timers/" + what, body, 20, function (status, data) {
            if (status === 200 && data && data.timers) { takeTimers(data); if (then) then(data); }
            else problem = explain(status, data);
        });
    }
    function startOffered() {
        var o = offer;
        offer = null;
        timerChange("add", { name: o.name, recipe: o.recipe, step: o.step, seconds: o.seconds }, function (data) {
            var id = 0;
            for (var i = 0; i < data.timers.length; i++) id = Math.max(id, data.timers[i].id);
            if (id) timerChange("start", { id: id });
        });
    }
    function leftOf(x) { return x.running ? x.endAt - clock : x.left; }
    function grain(ms) { return ms > 3600000 ? 300 : ms > 60000 ? 60 : 10; }   // seconds per step of the text
    function coarse(ms) {                            // more than an hour: 5 min steps; under a minute: 10 s steps
        if (ms <= 0) return "done";
        var g = grain(ms), shown = Math.ceil(ms / 1000 / g) * g;
        if (shown >= 3600) return Math.floor(shown / 3600) + " h" + (shown % 3600 ? " " + Math.round(shown % 3600 / 60) + " min" : "");
        if (shown >= 60) return Math.round(shown / 60) + " min";
        return shown + " s";
    }
    function seconds(n) { return coarse(n * 1000); }
    function ago(ms) {
        var m = Math.floor(-ms / 60000);
        return m < 1 ? "just now" : m < 60 ? m + " min ago" : Math.floor(m / 60) + " h " + (m % 60) + " min ago";
    }
    function retick() {                              // the next moment any timer's text changes, and ends
        clock = Date.now();
        var wait = 3600000;
        for (var i = 0; i < timers.length; i++) {
            var x = timers[i];
            if (!x.running) continue;
            var ms = x.endAt - clock;
            if (ms <= 0) {
                if (!alerted[x.id] && !alerting) { var a = Object.assign({}, alerted); a[x.id] = true; alerted = a; alerting = x; flashes = 6; flash.restart(); }
                wait = Math.min(wait, 60000);      // "done 2 min ago" moves once a minute
                continue;
            }
            var g = grain(ms) * 1000, shown = Math.ceil(ms / g) * g;
            wait = Math.min(wait, ms - (shown - g));
        }
        tick.interval = Math.max(200, wait + 50);
        tick.restart();
    }
    Timer { id: tick; repeat: false; onTriggered: root.retick() }

    // While a timer runs the tablet's Keep awake mod (rmKeepAwake, its docs/INTERFACE.md) keeps the screen on: the app
    // writes a timed hold, until a minute after the last running timer ends, again every minute, and 0 to let go. The
    // hold also ends by itself at its time, 3 minutes after the app stops writing it, and after 4 hours. Nothing goes
    // through the server. The strip says the screen stays on only when the mod's own state says so.
    property string awakeMod: ""                     // "yes", "no" (the mod is not on this tablet), "" not read yet
    property bool keptAwake: false                   // the mod's state: it holds, for this app's timers
    property bool awakeHeld: false                   // a hold of this app's is written and not let go
    readonly property real awakeUntil: {
        if (!alive || !awakeTimers || awakeMod !== "yes") return 0;
        var end = 0;
        for (var i = 0; i < timers.length; i++) if (timers[i].running) end = Math.max(end, timers[i].endAt);
        return end > 0 ? Math.ceil(end / 1000) + 60 : 0;
    }
    onAwakeUntilChanged: if (awakeUntil > 0) holdAwake(awakeUntil); else if (awakeHeld) holdAwake(0);
    Timer { id: awakeAgain; interval: 60000; repeat: true; running: root.awakeUntil > 0
            onTriggered: root.holdAwake(root.awakeUntil) }
    function holdAwake(until) {                      // the deadline in Unix seconds, or 0 to let go
        var x = new XMLHttpRequest();
        x.onreadystatechange = function () { if (x.readyState === XMLHttpRequest.DONE && root.alive) awakeRead.restart(); };
        try { x.open("PUT", "file:///run/rmkeepawake/holds/paprika"); x.send(String(Math.max(0, Math.floor(until))) + "\n"); } catch (e) { return; }
        awakeHeld = until > 0;
    }
    // the mod's state, a moment after each write (it takes a change within 3 seconds); empty: its service is not running
    Timer { id: awakeRead; interval: 3500; repeat: false; onTriggered: root.readAwake() }
    function readAwake() {
        var x = new XMLHttpRequest();
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE || !root.alive) return;
            var f = {};
            (x.responseText || "").trim().split(" ").forEach(function (w) { var i = w.indexOf("="); if (i > 0) f[w.slice(0, i)] = w.slice(i + 1); });
            root.keptAwake = f.holding === "yes" && (f.reasons || "").split(",").indexOf("paprika") >= 0;
        };
        try { x.open("GET", "file:///run/rmkeepawake/state"); x.send(); } catch (e) { keptAwake = false; }
    }
    function findAwakeMod() {                        // installed: its version file is there
        var x = new XMLHttpRequest();
        x.onreadystatechange = function () {
            if (x.readyState === XMLHttpRequest.DONE && root.alive) root.awakeMod = (x.responseText || "").trim() ? "yes" : "no";
        };
        try { x.open("GET", "file:///home/root/rmkeepawake/version.txt"); x.send(); } catch (e) { awakeMod = "no"; }
    }
    // the end of a timer, on a device without sound: the card turns black and white three times, then stays
    Timer { id: flash; interval: 1000; repeat: true
            onTriggered: { root.flashes -= 1; if (root.flashes <= 0) stop(); } }
    function dismissAlert() {
        var x = alerting;
        alerting = null; flashes = 0; flash.stop();
        if (x) timerChange("remove", { id: x.id });
    }

    Component.onCompleted: {
        stamp("made");
        var component = Qt.createComponent(configPath);
        if (component.status !== Component.Ready) {
            problem = "Settings file missing or broken: /home/root/.config/rmpaprika/config.qml";
            return;
        }
        config = component.createObject(root);
        if (!config || !config.url || !config.token) { problem = "config.qml needs both url and token"; return; }
        tickedLast = config.tickedLast === true;
        scrolling = config.scrolling === true;
        awakeTimers = config.awakeTimers !== false;
        openStore();
        findAwakeMod();
        showKept();
        if (config.debugShots === true) startShots();
        poll();
        checkNow();
    }

    // ---------- small building blocks ----------
    component Button: Rectangle {
        id: button
        property string label: ""
        property bool strong: false
        property real size: 30
        signal tapped
        height: 88 * root.u
        width: caption.implicitWidth + 48 * root.u
        color: strong ? "black" : "white"
        border.width: 3 * root.u
        border.color: "black"
        radius: 10 * root.u
        Text { id: caption; textFormat: Text.PlainText; anchors.centerIn: parent; text: button.label; color: button.strong ? "white" : "black"
               font.pixelSize: button.size * root.u; font.bold: button.strong }
        MouseArea { anchors.fill: parent; onClicked: button.tapped() }
    }

    // the running timers in one plain line: up to three, "+2" for more, and "SCREEN ON" before them while the
    // Keep awake mod holds the screen for them. A tap opens the sheet of all timers
    component TimerLine: Row {
        spacing: 18 * root.u
        Text { textFormat: Text.PlainText; visible: root.keptAwake; anchors.verticalCenter: parent.verticalCenter
               text: "SCREEN ON"; font.pixelSize: 18 * root.u; font.bold: true; font.letterSpacing: 2 * root.u; color: "#707070" }
        Repeater {
            model: root.timers.slice(0, 3)
            Row {
                spacing: 18 * root.u
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { visible: index > 0 || root.keptAwake; width: 2 * root.u; height: 34 * root.u; color: "#909090"
                            anchors.verticalCenter: parent.verticalCenter }
                Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 26 * root.u; color: "black"
                       text: modelData.name.slice(0, 18) + "  " + (modelData.running ? root.coarse(root.leftOf(modelData)) : "paused")
                       font.bold: modelData.running }
            }
        }
        Text { textFormat: Text.PlainText; visible: root.timers.length > 3; anchors.verticalCenter: parent.verticalCenter
               text: "+" + (root.timers.length - 3); font.pixelSize: 26 * root.u; color: "black" }
    }

    component IconButton: Item {
        id: iconButton
        property string icon: ""
        signal tapped
        width: 84 * root.u; height: 84 * root.u
        Image { anchors.centerIn: parent; width: 52 * root.u; height: 52 * root.u
                source: root.iconUrl(iconButton.icon); smooth: true; mipmap: true }
        MouseArea { anchors.fill: parent; onClicked: iconButton.tapped() }
    }
    component Choice: Column {                       // a question with two answers, one of them black; greyed when off
        id: choice
        property string question: ""
        property string first: ""
        property string second: ""
        property bool secondChosen: false
        property bool active: true
        signal picked(bool second)
        width: parent ? parent.width : 0
        spacing: 16 * root.u
        Text { textFormat: Text.PlainText; text: choice.question; font.pixelSize: 30 * root.u; font.bold: true
               color: choice.active ? "black" : "#a0a0a0" }
        Row {
            spacing: 14 * root.u
            enabled: choice.active
            opacity: choice.active ? 1 : 0.35
            Button { label: choice.first; strong: !choice.secondChosen; width: (choice.width - 14 * root.u) / 2
                     onTapped: choice.picked(false) }
            Button { label: choice.second; strong: choice.secondChosen; width: (choice.width - 14 * root.u) / 2
                     onTapped: choice.picked(true) }
        }
    }

    // a text box of the app's own keyboard: the add box above the list, and the boxes of an item being edited
    component Field: Rectangle {
        id: fieldBox
        property string value: ""
        property string hint: ""
        property bool active: false
        // more than one line (the notes): line breaks show as they are, and the end of the text stays in view
        property int lines: 1
        property bool caretHere: true                // the box shows root.typed, so the caret is root's
        readonly property string shown: {
            var v = lines > 1 ? value : value.replace(/\n/g, " / ");
            if (!active) return v;
            var at = caretHere ? Math.min(root.caretAt, value.length) : value.length;
            return v.slice(0, at) + "|" + v.slice(at);
        }
        signal tapped
        height: (lines > 1 ? 40 + 44 * lines : 96) * root.u; radius: 10 * root.u
        border.width: (active ? 5 : 2) * root.u; border.color: "black"
        Text { textFormat: Text.PlainText; anchors { fill: parent; margins: 20 * root.u }
               verticalAlignment: fieldBox.lines > 1 ? Text.AlignBottom : Text.AlignVCenter
               wrapMode: fieldBox.lines > 1 ? Text.Wrap : Text.NoWrap; clip: true
               text: fieldBox.value ? fieldBox.shown : (fieldBox.active ? "|" : fieldBox.hint)
               font.pixelSize: 34 * root.u; elide: fieldBox.lines > 1 ? Text.ElideNone : Text.ElideLeft
               color: (fieldBox.value || fieldBox.active) ? "black" : "#909090" }
        MouseArea { anchors.fill: parent; onClicked: fieldBox.tapped() }
    }

    // a box for a step, an ingredient line or the notes: as tall as the text up to maxHeight, then it scrolls; while
    // active a tap in it puts the caret there, and the caret is kept in view
    component TextBox: Rectangle {
        id: box
        property string value: ""
        property string hint: ""
        property bool active: false
        property real maxHeight: 400 * root.u
        property real minHeight: 96 * root.u
        signal tapped
        readonly property int at: Math.min(root.caretAt, value.length)
        height: Math.max(minHeight, Math.min(maxHeight, shownText.contentHeight + 40 * root.u))
        radius: 10 * root.u; border.width: (active ? 5 : 2) * root.u; border.color: "black"
        Flickable {
            id: boxFlick
            anchors { fill: parent; margins: 20 * root.u }
            clip: true; contentHeight: shownText.contentHeight
            interactive: contentHeight > height
            flickableDirection: Flickable.VerticalFlick; boundsBehavior: Flickable.StopAtBounds
            TextEdit {
                id: shownText
                width: boxFlick.width
                textFormat: TextEdit.PlainText; readOnly: true; activeFocusOnPress: false; selectByMouse: false
                wrapMode: TextEdit.Wrap; font.pixelSize: 34 * root.u
                text: box.value || (box.active ? "" : box.hint)
                color: box.value ? "black" : "#909090"
            }
            // the caret, drawn here: a read-only text shows none of its own
            Rectangle {
                id: caretMark
                visible: box.active
                readonly property rect r: (shownText.text, shownText.contentWidth, shownText.positionToRectangle(box.at))
                x: r.x; y: r.y; width: 4 * root.u; height: Math.max(r.height, 34 * root.u); color: "black"
                onYChanged: box.keepInView()
            }
            MouseArea {
                width: boxFlick.width; height: Math.max(boxFlick.height, shownText.contentHeight)
                onClicked: (mouse) => { if (!box.active) box.tapped(); else root.caret = shownText.positionAt(mouse.x, mouse.y); }
            }
        }
        function keepInView() {
            var top = caretMark.y, bottom = caretMark.y + caretMark.height;
            if (top < boxFlick.contentY) boxFlick.contentY = top;
            else if (bottom > boxFlick.contentY + boxFlick.height) boxFlick.contentY = Math.min(bottom - boxFlick.height, boxFlick.contentHeight - boxFlick.height);
        }
        onActiveChanged: if (active) Qt.callLater(keepInView)
    }

    // ---------- header ----------
    Item {
        id: header
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 28 * u }
        height: 116 * u
        // the app's logo, cropped to the drawing, 108 high, left of the name
        Image { id: logo; anchors.verticalCenter: parent.verticalCenter; height: 108 * u; width: Math.round(height * 63 / 87)
                sourceSize: Qt.size(width, height); fillMode: Image.PreserveAspectFit
                source: root.logoSvg; smooth: true }
        Text { id: title; textFormat: Text.PlainText; anchors { left: logo.right; leftMargin: 16 * u; verticalCenter: parent.verticalCenter }
               text: "rMPaprika"
               font.pixelSize: 46 * u; font.bold: true; color: "black" }
        Text { textFormat: Text.PlainText; anchors { left: title.right; right: icons.left; verticalCenter: parent.verticalCenter; margins: 20 * u }
               text: root.statusLine; font.pixelSize: 24 * u; color: "black"; wrapMode: Text.Wrap
               maximumLineCount: 2; elide: Text.ElideRight; horizontalAlignment: Text.AlignRight }
        Row { id: icons; anchors { right: parent.right; rightMargin: -16 * u; verticalCenter: parent.verticalCenter }
              IconButton { icon: "refresh"; onTapped: root.checkNow() }
              IconButton { icon: "settings"; onTapped: { root.closeKeyboard(); root.choosing = true; } }
              IconButton { icon: "close"; onTapped: root.close() } }
    }

    // ---------- tabs: Pantry and one per grocery list ----------
    Flickable {
        id: tabs
        anchors { top: header.bottom; left: parent.left; right: parent.right; leftMargin: 28 * u; rightMargin: 28 * u }
        height: 100 * u
        contentWidth: tabRow.width
        flickableDirection: Flickable.HorizontalFlick
        clip: true
        Row {
            id: tabRow
            spacing: 14 * u
            Button { visible: root.hasRecipes; label: "Recipes"; strong: root.recipesMode; size: 30
                     onTapped: { root.recipesTapped = Date.now(); root.recipe = null; root.currentKey = "recipes"; } }
            Repeater {
                model: root.sections
                Button { label: root.tabLabel(modelData); strong: modelData.key === root.currentKey; size: 30
                         onTapped: { root.currentKey = modelData.key; root.page = 0; } }
            }
        }
    }
    Rectangle { id: rule; anchors { top: tabs.bottom; left: parent.left; right: parent.right }
                height: 3 * u; color: "black" }

    // ---------- adding an item: a box above the list, the same for the pantry and every grocery list ----------
    Field {
        id: adder
        readonly property bool open: root.typing && !root.editing
        anchors { top: rule.bottom; left: parent.left; right: parent.right; margins: 28 * u }
        visible: !!(root.section && root.section.write_in)
        height: visible ? 96 * u : 0
        value: open ? root.typed : ""; active: open; hint: "+ Add item"
        onTapped: root.openAdd()
    }

    // ---------- move and remove: always in the same place, so the list never jumps ----------
    Item {
        id: actions
        visible: !root.recipesMode
        anchors { top: adder.bottom; left: parent.left; right: parent.right; margins: 28 * u
                  topMargin: (adder.visible ? 16 : 0) * u }
        height: 88 * u
        readonly property var action: (root.section && root.section.actions.length) ? root.section.actions[0] : null
        readonly property int ticked: {
            var n = 0;
            for (var i = 0; i < root.rows.length; i++)
                if (root.rows[i].kind === "item" && (root.rows[i].dim || root.rows[i].checked)) n++;
            return n;
        }
        Button { id: removeButton; visible: actions.ticked > 0; anchors.right: parent.right; size: 26
                 strong: root.confirmRemove
                 label: root.confirmRemove ? "Tap again: delete " + actions.ticked : "Remove"
                 onTapped: root.remove() }
        Button { visible: !!actions.action; size: 26
                 width: parent.width - (removeButton.visible ? removeButton.width + 14 * u : 0)
                 label: actions.action ? actions.action.text : ""; onTapped: root.move() }
        Rectangle { visible: !actions.action && actions.ticked === 0; anchors.fill: parent; radius: 10 * u
                    border.width: 2 * u; border.color: "#b0b0b0"; color: "white"
                    Text { textFormat: Text.PlainText; anchors.centerIn: parent; font.pixelSize: 26 * u; color: "#909090"
                           text: root.currentKey === "pantry" ? "Tick what you ran out of" : "Tick what is in the cart" } }
    }

    // ---------- the list, one page at a time ----------
    Item {
        id: listArea
        visible: !root.recipesMode
        anchors { top: actions.bottom; bottom: footer.top; left: parent.left; right: parent.right
                  leftMargin: 28 * u; rightMargin: 28 * u; topMargin: 8 * u }
        Text { textFormat: Text.PlainText; visible: root.rows.length === 0 && root.sections.length > 0; anchors.centerIn: parent
               text: root.currentKey === "pantry" ? "The pantry is empty." : "Nothing to buy."
               font.pixelSize: 32 * u; color: "black" }
        Text { textFormat: Text.PlainText; visible: root.sections.length === 0 && !root.problem; anchors.centerIn: parent
               text: "Loading..."; font.pixelSize: 32 * u; color: "black" }
        Flickable {
          anchors.fill: parent
          clip: true
          interactive: root.scrolling
          contentHeight: listColumn.height
          flickableDirection: Flickable.VerticalFlick
          boundsBehavior: Flickable.StopAtBounds
          Column {
            id: listColumn
            width: listArea.width
            Repeater {
                model: root.shownRows
                Item {
                    width: listArea.width
                    height: 96 * root.u
                    // an aisle name
                    Text { textFormat: Text.PlainText; visible: modelData.kind === "group"; anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 12 * root.u }
                           text: modelData.text.toUpperCase(); font.pixelSize: 24 * root.u; font.bold: true
                           font.letterSpacing: 2 * root.u; color: "black" }
                    Rectangle { visible: modelData.kind === "group"; anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: 2 * root.u; color: "black" }
                    // an item with its tick box
                    Rectangle { id: box; visible: modelData.kind === "item"
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 52 * root.u; height: 52 * root.u; radius: 6 * root.u
                                border.width: 3 * root.u; border.color: "black"
                                color: (modelData.checked || modelData.dim) ? "black" : "white"
                                Text { textFormat: Text.PlainText; anchors.centerIn: parent; visible: !!(modelData.checked || modelData.dim)
                                       text: "✓"; color: "white"; font.pixelSize: 40 * root.u; font.bold: true } }
                    Text { id: detail; textFormat: Text.PlainText; visible: modelData.kind === "item" && !!modelData.detail
                           anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                           width: visible ? Math.min(implicitWidth, parent.width * 0.4) : 0
                           text: modelData.detail || ""; font.pixelSize: 26 * root.u; color: "#707070"
                           elide: Text.ElideRight; horizontalAlignment: Text.AlignRight }
                    Text { id: name; textFormat: Text.PlainText; visible: modelData.kind !== "group"
                           anchors { left: parent.left; leftMargin: (modelData.kind === "item" ? 76 : 0) * root.u
                                     right: detail.left
                                     rightMargin: 16 * root.u; verticalCenter: parent.verticalCenter }
                           text: modelData.kind === "group" ? "" : modelData.text
                           font.pixelSize: 34 * root.u; elide: Text.ElideRight
                           font.strikeout: !!modelData.checked
                           color: (modelData.dim || modelData.checked) ? "#707070" : "black" }
                    MouseArea { anchors.fill: parent; enabled: modelData.kind === "item"
                                onClicked: root.toggle(modelData.uid); onPressAndHold: root.openEdit(modelData) }
                }
            }
          }
        }
    }

    // ---------- footer: pages ----------
    Item {
        id: footer
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 28 * u; bottomMargin: 28 * u + root.stripH }
        height: 96 * u
        visible: !root.typing && !root.recipesMode
        Row {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 14 * u
            visible: !root.scrolling && root.pageCount > 1
            Button { label: "<"; size: 34; width: 100 * root.u; opacity: root.page > 0 ? 1 : 0.3
                     onTapped: if (root.page > 0) root.page -= 1 }
            Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; text: (root.page + 1) + " / " + root.pageCount
                   font.pixelSize: 30 * u; color: "black" }
            Button { label: ">"; size: 34; width: 100 * root.u; opacity: root.page < root.pageCount - 1 ? 1 : 0.3
                     onTapped: if (root.page < root.pageCount - 1) root.page += 1 }
        }
    }

    // a page turner: "<", "2 / 5", ">"
    component Pager: Row {
        id: pager
        property int current: 0
        property int count: 1
        signal turned(int to)
        spacing: 14 * root.u
        visible: count > 1
        Button { label: "<"; size: 34; width: 100 * root.u; opacity: pager.current > 0 ? 1 : 0.3
                 onTapped: if (pager.current > 0) pager.turned(pager.current - 1) }
        Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; text: (pager.current + 1) + " / " + pager.count
               font.pixelSize: 30 * root.u; color: "black" }
        Button { label: ">"; size: 34; width: 100 * root.u; opacity: pager.current < pager.count - 1 ? 1 : 0.3
                 onTapped: if (pager.current < pager.count - 1) pager.turned(pager.current + 1) }
    }

    // a recipe's photo, or a grey square when it has none
    component Photo: Rectangle {
        id: photoBox
        property string uid: ""
        property string size: "s"
        readonly property string picture: root.photos[uid + "/" + size] || ""
        color: "#e4e4e4"; radius: 8 * root.u
        Image { anchors.fill: parent; source: photoBox.picture; visible: !!photoBox.picture; asynchronous: true
                fillMode: Image.PreserveAspectCrop; clip: true; smooth: true }
    }

    // ---------- the recipes: the library ----------
    Item {
        id: libraryView
        visible: root.recipesMode
        anchors { top: rule.bottom; bottom: parent.bottom; left: parent.left; right: parent.right
                  leftMargin: 28 * u; rightMargin: 28 * u }

        // the menu button, the view with its count, the search box
        Item {
            id: libTop
            anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: 16 * u }
            height: 96 * u
            Rectangle {
                id: menuButton
                width: 96 * u; height: 96 * u; radius: 10 * u
                border.width: 3 * u; border.color: "black"; color: root.menuOpen ? "#d0d0d0" : "white"
                Column { anchors.centerIn: parent; spacing: 10 * root.u
                         Repeater { model: 3; Rectangle { width: 44 * root.u; height: 5 * root.u; color: "black" } } }
                MouseArea { anchors.fill: parent; onClicked: { root.closeKeyboard(); root.menuOpen = !root.menuOpen; } }
            }
            Text { textFormat: Text.PlainText; id: viewName; anchors { left: menuButton.right; leftMargin: 20 * u; verticalCenter: parent.verticalCenter }
                   width: Math.min(implicitWidth, parent.width * 0.42); elide: Text.ElideRight
                   text: root.viewTitle; font.pixelSize: 36 * u; font.bold: true; color: "black" }
            Text { textFormat: Text.PlainText; id: viewCount; anchors { left: viewName.right; leftMargin: 12 * u; verticalCenter: parent.verticalCenter }
                   text: root.library ? root.library.count : ""; font.pixelSize: 30 * u; color: "#707070" }
            Field { anchors { left: viewCount.right; leftMargin: 20 * u; right: parent.right; verticalCenter: parent.verticalCenter }
                    value: root.searching ? root.typed : root.libQuery; active: root.searching; hint: "Search"
                    onTapped: root.openSearch() }
        }

        // the recipes on this page
        Item {
            id: libList
            anchors { top: libTop.bottom; topMargin: 16 * u; left: parent.left; right: parent.right
                      bottom: libFooter.top; bottomMargin: root.typing ? keyboard.height - libFooter.height - 28 * u : 0 }
            Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 2 * u; color: "black" }
            Text { textFormat: Text.PlainText
                visible: root.libRecipes.length === 0
                anchors.centerIn: parent; width: parent.width; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 32 * u; color: "black"
                text: !root.library ? "Loading the recipes..."
                    : root.libQuery ? "No recipe matches \"" + root.libQuery + "\"."
                    : root.library.reading ? "Reading the recipes from Paprika..."
                    : root.library.error ? "The recipes could not be read: " + root.library.error
                    : "No recipes here."
            }
            Column {
                anchors { top: parent.top; left: parent.left; right: parent.right }
                Repeater {
                    model: root.libShown
                    Item {
                        width: libList.width; height: 136 * root.u
                        Photo { id: thumb; uid: modelData.uid; size: "s"
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 112 * root.u; height: 112 * root.u }
                        Column {
                            anchors { left: thumb.right; leftMargin: 24 * root.u; right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 6 * root.u
                            Text { textFormat: Text.PlainText; width: parent.width; text: modelData.name; font.pixelSize: 32 * root.u; font.bold: true
                                   color: "black"; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap }
                            Text { textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; font.pixelSize: 24 * root.u; color: "#606060"
                                   text: (modelData.rating ? root.stars(modelData.rating) + "   " : "") + modelData.category }
                        }
                        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                    height: 1 * root.u; color: "#b0b0b0" }
                        MouseArea { anchors.fill: parent; onClicked: { root.closeKeyboard(); root.openRecipe(modelData.uid); } }
                    }
                }
            }
        }

        Item {
            id: libFooter
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right; bottomMargin: 28 * u + root.stripH }
            height: 96 * u
            visible: !root.typing
            Pager { anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    current: root.libPage; count: root.libPageCount; onTurned: (to) => root.libPage = to }
            Button { visible: !!root.libQuery; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                     label: "Clear search"; size: 26; onTapped: { root.typed = ""; root.libQuery = ""; root.libPage = 0; root.loadLibrary(); } }
        }
    }

    // ---------- the recipes: the side menu of views, categories, cookbooks and sort ----------
    component MenuRow: Item {
        id: menuRow
        property string label: ""
        property bool chosen: false
        property int depth: 0
        signal tapped
        width: parent ? parent.width : 0; height: visible ? 88 * root.u : 0
        Rectangle { visible: menuRow.chosen; width: 8 * root.u; height: parent.height - 20 * root.u
                    anchors.verticalCenter: parent.verticalCenter; color: "black" }
        Text { textFormat: Text.PlainText; anchors { left: parent.left; leftMargin: (28 + 36 * menuRow.depth) * root.u; right: parent.right; verticalCenter: parent.verticalCenter }
               text: menuRow.label; elide: Text.ElideRight; font.pixelSize: 32 * root.u; font.bold: menuRow.chosen; color: "black" }
        MouseArea { anchors.fill: parent; onClicked: menuRow.tapped() }
    }
    component MenuLabel: Text { textFormat: Text.PlainText
        width: parent ? parent.width : 0; height: visible ? 72 * root.u : 0; verticalAlignment: Text.AlignBottom
        leftPadding: 28 * root.u; bottomPadding: 10 * root.u
        font.pixelSize: 24 * root.u; font.bold: true; font.letterSpacing: 2 * root.u; color: "#606060"
    }
    Item {
        id: sideMenu
        visible: root.recipesMode && root.menuOpen
        anchors { top: rule.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        property int menuPage: 0
        onVisibleChanged: menuPage = 0
        MouseArea { anchors.fill: parent; onClicked: root.menuOpen = false }   // a tap beside the menu closes it
        Rectangle {
            id: menuPanel
            anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
            width: 640 * u; color: "white"
            MouseArea { anchors.fill: parent }
            Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 3 * u; color: "black" }
            Flickable {
                id: menuFlick
                anchors { top: parent.top; left: parent.left; right: parent.right; bottom: menuPager.top; rightMargin: 3 * u; topMargin: 8 * u }
                clip: true; interactive: false; contentHeight: menuColumn.height
                readonly property real step: Math.max(1, height - 88 * root.u)
                readonly property int pageCount: contentHeight <= height ? 1 : Math.ceil((contentHeight - height) / step) + 1
                contentY: Math.max(0, Math.min(sideMenu.menuPage * step, contentHeight - height))
                Column {
                    id: menuColumn
                    width: menuFlick.width
                    Repeater {
                        model: [["all", "All Recipes"], ["recent", "Most Recent"], ["top", "Top Rated"],
                                ["favorites", "Favorites"], ["pinned", "Pinned"], ["uncategorized", "Uncategorized"]]
                        MenuRow { label: modelData[1]; chosen: root.libView === modelData[0]; onTapped: root.chooseView(modelData[0]) }
                    }
                    MenuLabel { visible: !!root.library && root.library.categories.length > 0; text: "CATEGORIES" }
                    Repeater {
                        model: root.library ? root.library.categories : []
                        MenuRow { label: modelData.name; depth: modelData.depth; chosen: root.libView === "category:" + modelData.uid
                                  onTapped: root.chooseView("category:" + modelData.uid) }
                    }
                    MenuLabel { visible: !!root.library && root.library.cookbooks.length > 1; text: "COOKBOOKS" }
                    MenuRow { visible: !!root.library && root.library.cookbooks.length > 1; label: "All cookbooks"
                              chosen: root.libCookbook === ""; onTapped: root.chooseCookbook("") }
                    Repeater {
                        model: (root.library && root.library.cookbooks.length > 1) ? root.library.cookbooks : []
                        MenuRow { label: modelData.name; chosen: root.libCookbook === modelData.uid; onTapped: root.chooseCookbook(modelData.uid) }
                    }
                    MenuLabel { text: "SORT BY" }
                    Repeater {
                        model: [["name", "Name"], ["rating", "Rating"], ["recent", "Newest"], ["total", "Total time"]]
                        MenuRow { label: modelData[1]; chosen: root.effectiveSort === modelData[0]; onTapped: root.chooseSort(modelData[0]) }
                    }
                }
            }
            Pager { id: menuPager; anchors { bottom: parent.bottom; left: parent.left; margins: 28 * u }
                    height: visible ? 88 * u : 0
                    current: sideMenu.menuPage; count: menuFlick.pageCount; onTurned: (to) => sideMenu.menuPage = to }
        }
    }

    // ---------- the recipes: one recipe ----------
    Rectangle {
        id: recipeView
        visible: !!root.recipe
        anchors { top: header.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        color: "white"
        MouseArea { anchors.fill: parent }           // taps do not reach the library underneath
        Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 3 * u; color: "black" }
        readonly property var r: root.recipe || ({})

        Button { id: back; anchors { top: parent.top; left: parent.left; margins: 28 * u; topMargin: 20 * u }
                 label: "< Recipes"; size: 28; onTapped: root.recipe = null }

        // the photo left; the name, stars and source right; then the cookbook and category, and the times
        Item {
            id: recipeHead
            anchors { top: back.bottom; left: parent.left; right: parent.right; margins: 28 * u; topMargin: 20 * u }
            height: Math.max(bigPhoto.visible ? bigPhoto.height : 0, headText.height)
            Photo { id: bigPhoto; visible: !!recipeView.r.photo; uid: recipeView.r.uid || ""; size: "l"
                    width: 280 * u; height: 280 * u }
            Column {
                id: headText
                anchors { left: bigPhoto.visible ? bigPhoto.right : parent.left; leftMargin: bigPhoto.visible ? 28 * u : 0; right: parent.right }
                spacing: 10 * u
                Text { textFormat: Text.PlainText; width: parent.width; text: recipeView.r.name || ""; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                       font.pixelSize: 40 * u; font.bold: true; color: "black" }
                Text { textFormat: Text.PlainText; visible: !!recipeView.r.rating; text: root.stars(recipeView.r.rating || 0); font.pixelSize: 32 * u; color: "black" }
                Row {
                    spacing: 12 * root.u
                    Button { label: recipeView.r.favorite ? "\u2665 Favorite" : "\u2661 Favorite"; size: 26; strong: !!recipeView.r.favorite
                             onTapped: root.recipeEdit("favorite", !recipeView.r.favorite) }
                    Button { label: recipeView.r.pinned ? "Pinned" : "Pin"; size: 26; strong: !!recipeView.r.pinned
                             onTapped: root.recipeEdit("pinned", !recipeView.r.pinned) }
                    Button { label: "Edit"; size: 26; onTapped: { root.closeKeyboard(); root.scaleOpen = false; root.groc = null; root.editOpen = true; } }
                    Text { textFormat: Text.PlainText; visible: root.editBusy; anchors.verticalCenter: parent.verticalCenter; text: "Saving to Paprika..."
                           font.pixelSize: 24 * root.u; font.italic: true; color: "black" }
                }
                Text { textFormat: Text.PlainText; visible: !!recipeView.r.source; width: parent.width; elide: Text.ElideRight
                       text: recipeView.r.source || ""; font.pixelSize: 26 * u; color: "#606060" }
                Text { textFormat: Text.PlainText; width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 26 * u; color: "#606060"
                       text: (recipeView.r.cookbook || "") + " > " + (recipeView.r.categories || []).join(", ") }
                Text { textFormat: Text.PlainText
                    width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 26 * u; color: "black"
                    readonly property var parts: {
                        var p = [], r = recipeView.r;
                        if (r.prep) p.push("Prep " + r.prep);
                        if (r.cook) p.push("Cook " + r.cook);
                        if (r.total) p.push("Total " + r.total);
                        if (r.servings) p.push("Serves " + r.servings);
                        return p;
                    }
                    visible: parts.length > 0; text: parts.join("    ")
                }
            }
        }

        // Ingredients | Directions
        Row {
            id: recipeTabs
            anchors { top: recipeHead.bottom; left: parent.left; right: parent.right; margins: 28 * u; topMargin: 24 * u }
            spacing: 14 * u
            Button { label: "Ingredients"; strong: root.recipeTab === "ingredients"; width: (recipeTabs.width - 14 * root.u) / 2
                     onTapped: root.recipeTab = "ingredients" }
            Button { label: "Directions"; strong: root.recipeTab === "directions"; width: (recipeTabs.width - 14 * root.u) / 2
                     onTapped: root.recipeTab = "directions" }
        }

        // the directions, not cooking yet: a row fixed above every page: Start cooking, and with a step highlighted
        // Start at step N and Edit step (holding a step or a line edits it too)
        Row {
            id: cookRow
            visible: root.recipeTab === "directions" && root.cookSteps.length > 0 && !root.cooking
            anchors { top: recipeTabs.bottom; left: parent.left; margins: 28 * u; topMargin: 16 * u }
            height: visible ? 96 * u : 0
            spacing: 16 * u
            Button { label: "Start cooking"; size: 30; onTapped: root.startCooking() }
            Button { visible: root.litNumber > 0; label: "Start at step " + root.litNumber; size: 30
                     onTapped: root.startCooking(root.recipe.marks.step) }
            Button { visible: root.litNumber > 0; label: "Edit step"; size: 30
                     onTapped: root.openLineEdit("step", root.recipe.marks.step) }
        }

        // the tab's rows, a page at a time (or scrolling, as the settings choose)
        Flickable {
            id: recipeBody
            anchors { top: cookRow.visible ? cookRow.bottom : recipeTabs.bottom; topMargin: 16 * u; left: parent.left; right: parent.right
                      leftMargin: 28 * u; rightMargin: 28 * u; bottom: recipeFooter.top }
            clip: true; interactive: root.scrolling
            contentHeight: recipeColumn.height
            flickableDirection: Flickable.VerticalFlick; boundsBehavior: Flickable.StopAtBounds
            readonly property real step: Math.max(1, height - 64 * root.u)
            readonly property int pageCount: contentHeight <= height ? 1 : Math.ceil((contentHeight - height) / step) + 1
            Binding { target: recipeBody; property: "contentY"; when: !root.scrolling && !root.cooking
                      value: Math.max(0, Math.min(root.recipePage * recipeBody.step, recipeBody.contentHeight - recipeBody.height)) }
            Binding { target: recipeBody; property: "contentY"; when: root.cooking
                      value: Math.max(0, Math.min(root.cookTop - 24 * root.u, recipeBody.contentHeight - recipeBody.height)) }
            onPageCountChanged: if (root.recipePage >= pageCount) root.recipePage = pageCount - 1
            Column {
                id: recipeColumn
                width: recipeBody.width
                Repeater {
                    id: recipeRepeater
                    model: root.recipeRows
                    Item {
                        id: row
                        // cooking: the current step is boxed and the others are grey; else the highlighted step
                        readonly property bool lit: modelData.kind === "step" && !!root.recipe
                                                    && (root.cooking ? root.cookStep === modelData.i : root.recipe.marks.step === modelData.i)
                        readonly property bool grey: root.cooking && modelData.kind === "step" && !lit
                        readonly property bool struck: modelData.kind === "ingredient" && root.crossed(modelData.i)
                        readonly property bool small: modelData.kind === "heading" || modelData.kind === "toggle"
                        width: recipeColumn.width
                        height: modelData.kind === "scalebar" ? 120 * root.u
                              : body.implicitHeight + (uses.visible ? uses.implicitHeight + 10 * root.u : 0)
                                + (small ? 40 : 28) * root.u
                        // a highlighted step: a light grey fill with a thick black left edge
                        Rectangle { visible: row.lit; anchors.fill: parent; color: "#e6e6e6"
                                    Rectangle { width: 8 * root.u; height: parent.height; color: "black" } }
                        // below the texts, so that a tap on a duration reaches its link
                        MouseArea {
                            anchors.fill: parent
                            enabled: modelData.kind === "ingredient" || modelData.kind === "step" || modelData.kind === "toggle"
                            onClicked: {
                                if (modelData.kind === "toggle") root.showDescription = !root.showDescription;
                                else if (root.cooking && modelData.kind === "step") root.cookStep = modelData.i;
                                else root.mark(modelData.kind, modelData.i);
                            }
                            onPressAndHold: if (modelData.kind !== "toggle") root.openLineEdit(modelData.kind, modelData.i)
                        }
                        Row { visible: modelData.kind === "scalebar"; anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                              spacing: 16 * root.u
                            Button { label: root.scaleLabel; size: 28; onTapped: { root.closeKeyboard(); root.groc = null; root.scaleOpen = true; } }
                            Button { label: "Add to groceries"; size: 28; onTapped: root.openGroceries("") }
                            Text { textFormat: Text.PlainText; text: root.grocNote; visible: !!root.grocNote; anchors.verticalCenter: parent.verticalCenter
                                   font.pixelSize: 26 * root.u; font.italic: true; color: "black" }
                        }
                        Text { textFormat: Text.PlainText; visible: modelData.kind === "step"
                               anchors { left: parent.left; leftMargin: 20 * root.u; top: body.top }
                               text: modelData.n || ""; font.pixelSize: 32 * root.u; font.bold: true
                               color: row.grey ? "#909090" : "black" }
                        Text {
                            id: body
                            visible: modelData.kind !== "start" && modelData.kind !== "scalebar"
                            anchors { left: parent.left; right: parent.right; top: parent.top
                                      leftMargin: (modelData.kind === "step" ? 76 : modelData.kind === "ingredient" ? 8 : 0) * root.u
                                      rightMargin: 12 * root.u; topMargin: (row.small ? 26 : 14) * root.u }
                            // escaped by esc(): recipeRows builds every row's text from esc(), and its own tags only
                            text: modelData.text; textFormat: Text.StyledText; wrapMode: Text.Wrap
                            font.pixelSize: (row.small ? 24 : 32) * root.u
                            font.bold: row.small
                            font.letterSpacing: (row.small ? 2 : 0) * root.u
                            font.strikeout: row.struck
                            color: row.struck || row.grey || modelData.kind === "note" ? "#808080" : "black"
                            linkColor: color
                            onLinkActivated: (link) => root.offerTimer(modelData.i, parseInt(link))
                        }
                        // cooking: what the current step uses
                        Text { textFormat: Text.PlainText
                            id: uses
                            visible: row.lit && root.cooking && !!modelData.uses
                            anchors { left: body.left; right: body.right; top: body.bottom; topMargin: 10 * root.u }
                            text: modelData.uses || ""; wrapMode: Text.Wrap; font.pixelSize: 26 * root.u; color: "#505050"
                        }
                    }
                }
            }
        }

        Item {
            id: recipeFooter
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 28 * u
                      bottomMargin: root.timersInFooter ? 10 * u : 28 * u + root.stripH }
            height: 88 * u
            Row {                                    // cooking: big targets for the next and the previous step
                visible: root.cooking
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 14 * root.u
                Button { label: "< Previous"; size: 28; width: 230 * root.u; opacity: root.cookSteps.indexOf(root.cookStep) > 0 ? 1 : 0.3
                         onTapped: root.cookMove(-1) }
                Text { textFormat: Text.PlainText; width: parent.width - 3 * 14 * root.u - 230 * root.u - 230 * root.u - 150 * root.u
                       anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignHCenter
                       text: "Step " + (root.cookSteps.indexOf(root.cookStep) + 1) + " of " + root.cookSteps.length
                       font.pixelSize: 30 * root.u; font.bold: true; color: "black" }
                Button { label: "Next >"; size: 28; width: 230 * root.u
                         opacity: root.cookSteps.indexOf(root.cookStep) < root.cookSteps.length - 1 ? 1 : 0.3
                         onTapped: root.cookMove(1) }
                Button { label: "Stop"; size: 28; width: 150 * root.u; onTapped: root.cookStep = -1 }
            }
            Pager { visible: !root.cooking && !root.scrolling && recipeBody.pageCount > 1
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    current: root.recipePage; count: recipeBody.pageCount; onTurned: (to) => root.recipePage = to }
            TimerLine { id: footerTimers; visible: root.timersInFooter && root.timers.length > 0
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
            MouseArea { visible: footerTimers.visible; anchors.fill: footerTimers; anchors.margins: -12 * u
                        onClicked: root.timersOpen = true }
        }
    }

    // ---------- Edit: rating, times, notes and categories; each change is saved at once ----------
    Rectangle {
        id: editSheet
        visible: root.editOpen && !!root.recipe
        anchors { top: header.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        color: "white"
        MouseArea { anchors.fill: parent }
        readonly property var r: root.recipe || ({})
        Flickable {
            id: editFlick
            anchors { top: parent.top; left: parent.left; right: parent.right; bottom: editDone.top; margins: 28 * root.u; topMargin: 32 * root.u }
            contentHeight: editColumn.height; clip: true
            Column {
                id: editColumn
                width: parent.width
                spacing: 20 * root.u
                Text { textFormat: Text.PlainText; text: "Edit " + (editSheet.r.name || ""); width: parent.width; elide: Text.ElideRight
                       font.pixelSize: 40 * root.u; font.bold: true; color: "black" }
                Text { textFormat: Text.PlainText; text: "Each change is saved to Paprika at once." + (root.editBusy ? "  Saving..." : "")
                       font.pixelSize: 24 * root.u; color: "#606060" }
                Text { textFormat: Text.PlainText; text: "RATING"; font.pixelSize: 24 * root.u; font.bold: true; font.letterSpacing: 2 * root.u; color: "#606060" }
                Row {
                    spacing: 10 * root.u
                    Repeater {
                        model: 6
                        Button { label: index === 0 ? "None" : root.stars(index).slice(0, index); size: 28
                                 strong: (editSheet.r.rating || 0) === index
                                 onTapped: root.recipeEdit("rating", index) }
                    }
                }
                Text { textFormat: Text.PlainText; text: "TIMES"; font.pixelSize: 24 * root.u; font.bold: true; font.letterSpacing: 2 * root.u; color: "#606060" }
                Row {
                    spacing: 10 * root.u
                    Repeater {
                        model: [["prep", "Prep"], ["cook", "Cook"], ["total", "Total"]]
                        Field { width: (editColumn.width - 20 * root.u) / 3; hint: modelData[1]
                                value: root.recEdit && root.recEdit.field === modelData[0] ? root.typed : (editSheet.r[modelData[0]] ? modelData[1] + ": " + editSheet.r[modelData[0]] : "")
                                active: !!root.recEdit && root.recEdit.field === modelData[0]
                                onTapped: root.openTextEdit(modelData[0], modelData[1] + " time", editSheet.r[modelData[0]]) }
                    }
                }
                Text { textFormat: Text.PlainText; text: "NOTES"; font.pixelSize: 24 * root.u; font.bold: true; font.letterSpacing: 2 * root.u; color: "#606060" }
                TextBox { id: notesBox; width: editColumn.width; hint: "Notes"; minHeight: 172 * root.u; maxHeight: 392 * root.u
                          value: root.recEdit && root.recEdit.field === "notes" ? root.typed : (editSheet.r.notes || "")
                          active: !!root.recEdit && root.recEdit.field === "notes"
                          onTapped: root.openTextEdit("notes", "Notes", editSheet.r.notes)
                          // in view above the keyboard while it is edited
                          onActiveChanged: if (active) Qt.callLater(function () {
                              editFlick.contentY = Math.max(0, Math.min(notesBox.y - 20 * root.u, editFlick.contentHeight - editFlick.height));
                          }) }
                Text { textFormat: Text.PlainText; text: "CATEGORIES"; font.pixelSize: 24 * root.u; font.bold: true; font.letterSpacing: 2 * root.u; color: "#606060" }
                Flow {
                    width: editColumn.width
                    spacing: 10 * root.u
                    Repeater {
                        model: root.library ? root.library.categories : []
                        Button { label: modelData.name; size: 26
                                 strong: (editSheet.r.categoryUids || []).indexOf(modelData.uid) >= 0
                                 onTapped: root.toggleCategory(modelData.uid) }
                    }
                }
                Text { textFormat: Text.PlainText; width: editColumn.width; wrapMode: Text.WordWrap; font.pixelSize: 24 * root.u; color: "#606060"
                       text: "To change one ingredient line or step, hold it in the recipe." }
            }
        }
        // above the keyboard while it is open; what was typed is saved, not lost
        Button { id: editDone; anchors { right: parent.right; bottom: parent.bottom; margins: 28 * root.u
                                         bottomMargin: root.typing ? keyboard.height + 16 * root.u : 36 * root.u + root.stripH }
                 label: "Done"; strong: true; size: 30
                 onTapped: {
                     if (root.recEdit && root.typed.trim() !== String(root.recEdit.was || "").trim()) root.saveRecEdit();
                     root.closeKeyboard(); root.editOpen = false;
                 } }
    }

    // ---------- add to groceries: a sheet over the recipe ----------
    Rectangle {
        id: grocSheet
        visible: !!root.groc && !!root.recipe
        anchors { top: header.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        color: "white"
        MouseArea { anchors.fill: parent }
        Column {
            id: grocColumn
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 28 * u; topMargin: 32 * u }
            spacing: 18 * u
            Text { textFormat: Text.PlainText; text: "Add to groceries"; font.pixelSize: 40 * u; font.bold: true; color: "black" }
            Row {
                spacing: 16 * root.u
                Text { textFormat: Text.PlainText; text: "List:"; font.pixelSize: 30 * root.u; color: "black"; anchors.verticalCenter: parent.verticalCenter }
                Button { id: grocListButton; label: root.grocListName + (root.groc && root.groc.newList ? "  (new list)" : "") + "   \u25BE"; size: 30
                         onTapped: root.grocMenu = !root.grocMenu }
            }
            Text { textFormat: Text.PlainText; width: grocColumn.width; wrapMode: Text.WordWrap; font.pixelSize: 24 * u; color: "#606060"
                   text: "What the pantry has in stock, or the list has already, starts unticked." }
            Repeater {
                model: root.grocRows.slice(root.groc ? root.groc.page * root.grocPer : 0, root.groc ? (root.groc.page + 1) * root.grocPer : 0)
                Item {
                    width: grocColumn.width
                    height: (modelData.heading !== undefined ? 56 : 84) * root.u
                    Text { textFormat: Text.PlainText; visible: modelData.heading !== undefined; anchors.bottom: parent.bottom
                           text: (modelData.heading || "").toUpperCase(); font.pixelSize: 24 * root.u; font.bold: true
                           font.letterSpacing: 2 * root.u; color: "#606060" }
                    Rectangle { id: box; visible: modelData.heading === undefined
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 52 * root.u; height: 52 * root.u; radius: 6 * root.u
                                border.width: 3 * root.u; border.color: "black"
                                color: root.groc && root.groc.pick[modelData.i] ? "black" : "white" }
                    Text { textFormat: Text.PlainText; visible: modelData.heading === undefined
                           anchors { left: box.right; leftMargin: 24 * root.u; right: parent.right; verticalCenter: parent.verticalCenter }
                           elide: Text.ElideRight; font.pixelSize: 30 * root.u; color: "black"
                           text: (modelData.line || "") + (root.crossed(modelData.i) ? "   (crossed off)" : modelData.pantry ? "   (in the pantry)" : (modelData.onList && !root.groc.newList) ? "   (on the list)" : "") }
                    MouseArea { anchors.fill: parent; enabled: modelData.heading === undefined; onClicked: root.grocToggle(modelData.i) }
                }
            }
        }
        Row {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 28 * root.u; bottomMargin: 36 * root.u + root.stripH }
            spacing: 16 * root.u
            Pager { current: root.groc ? root.groc.page : 0; count: Math.max(1, Math.ceil(root.grocRows.length / root.grocPer))
                    onTurned: function (to) { var g = Object.assign({}, root.groc); g.page = to; root.groc = g; } }
            Button { label: "Cancel"; size: 30; onTapped: { root.grocMenu = false; root.groc = null; } }
            Button { label: root.grocCount ? "Add " + root.grocCount + (root.grocCount === 1 ? " item" : " items") : "Nothing chosen"
                     strong: root.grocCount > 0; size: 30; onTapped: root.addGroceries() }
        }
        // the lists to choose from, under the list's button, and a new one named after the recipe
        MouseArea { anchors.fill: parent; visible: root.grocMenu; onClicked: root.grocMenu = false }
        Rectangle {
            visible: root.grocMenu
            x: grocColumn.x + grocListButton.parent.x + grocListButton.x
            y: grocColumn.y + grocListButton.parent.y + grocListButton.y + grocListButton.height + 8 * root.u
            width: Math.max(grocListButton.width, 560 * root.u)
            height: grocChoices.height + 16 * root.u
            color: "white"; border.width: 3 * root.u; border.color: "black"
            Column {
                id: grocChoices
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 8 * root.u }
                Repeater {
                    model: root.groc ? root.groc.lists : []
                    MenuRow { label: modelData.name; chosen: !!root.groc && !root.groc.newList && root.groc.list === modelData.uid
                              onTapped: root.grocChoose(modelData.uid) }
                }
                MenuRow { label: "New list: " + (root.recipe ? root.recipe.name : ""); chosen: !!root.groc && !!root.groc.newList
                          onTapped: root.grocChooseNew() }
            }
        }
    }

    // ---------- Scale & Convert: a sheet over the recipe's top; the server does the arithmetic ----------
    Rectangle {
        id: scaleSheet
        visible: root.scaleOpen && !!root.recipe
        anchors { top: header.bottom; left: parent.left; right: parent.right }
        height: scaleColumn.height + 64 * u
        color: "white"
        MouseArea { anchors.fill: parent }
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 4 * u; color: "black" }
        Column {
            id: scaleColumn
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 28 * u; topMargin: 32 * u }
            spacing: 22 * u
            Text { textFormat: Text.PlainText; text: "Scale & Convert"; font.pixelSize: 40 * u; font.bold: true; color: "black" }
            Text { textFormat: Text.PlainText; text: "SCALE"; font.pixelSize: 24 * u; font.bold: true; font.letterSpacing: 2 * u; color: "#606060" }
            Row {
                spacing: 10 * root.u
                Repeater {
                    model: ["1/4", "1/3", "1/2", "1", "2", "3", "4"]
                    Button { label: modelData; size: 30; width: (scaleColumn.width - 6 * 10 * root.u) / 7
                             strong: root.scaleNow.scale === modelData
                             onTapped: root.setScale(modelData, root.scaleNow.units) }
                }
            }
            Field { width: scaleColumn.width; hint: "Type a scale: 1.5, 3/4 or 50%"
                    value: root.scaleTyping ? root.typed : (["1/4", "1/3", "1/2", "1", "2", "3", "4"].indexOf(root.scaleNow.scale) < 0 ? root.scaleNow.scale + " x" : "")
                    active: root.scaleTyping; onTapped: root.openScaleTyping() }
            Text { textFormat: Text.PlainText; text: "UNITS"; font.pixelSize: 24 * u; font.bold: true; font.letterSpacing: 2 * u; color: "#606060" }
            Row {
                spacing: 10 * root.u
                Repeater {
                    model: [["", "As written"], ["us", "US"], ["metric", "Metric"]]
                    Button { label: modelData[1]; size: 30; width: (scaleColumn.width - 2 * 10 * root.u) / 3
                             strong: (root.scaleNow.units || "") === modelData[0]
                             onTapped: root.setScale(root.scaleNow.scale, modelData[0]) }
                }
            }
            Row {
                spacing: 10 * root.u
                Button { label: "Reset"; size: 30; width: (scaleColumn.width - 10 * root.u) / 2
                         onTapped: { root.closeKeyboard(); root.setScale("1", ""); } }
                Button { label: "Done"; strong: true; size: 30; width: (scaleColumn.width - 10 * root.u) / 2
                         onTapped: { root.closeKeyboard(); root.scaleOpen = false; } }
            }
        }
    }

    // ---------- timers: the strip at the bottom, the sheet of all of them, the card of a duration, the alert ----------
    Item {
        id: strip
        visible: root.stripH > 0 && root.timers.length > 0 && !root.timersInFooter
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 28 * u; bottomMargin: 10 * u }
        height: 56 * u
        Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 2 * root.u; color: "#c0c0c0" }
        TimerLine { anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
        MouseArea { anchors.fill: parent; onClicked: root.timersOpen = true }
    }

    Rectangle {
        visible: root.timersOpen
        anchors { top: header.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        color: "white"
        MouseArea { anchors.fill: parent }
        Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 3 * u; color: "black" }
        Column {
            anchors { fill: parent; margins: 28 * u; topMargin: 40 * u }
            spacing: 24 * u
            Text { textFormat: Text.PlainText; text: "Timers"; font.pixelSize: 40 * u; font.bold: true; color: "black" }
            Text { textFormat: Text.PlainText; visible: !root.timers.length; text: "No timers. Tap a time in a recipe's directions to start one."
                   width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 30 * u; color: "#606060" }
            Repeater {
                model: root.timers
                Item {
                    width: parent.width; height: 120 * root.u
                    Column {
                        anchors { left: parent.left; right: buttons.left; rightMargin: 20 * root.u; verticalCenter: parent.verticalCenter }
                        Text { textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; text: modelData.name; font.pixelSize: 30 * root.u; font.bold: true; color: "black" }
                        Text { textFormat: Text.PlainText; font.pixelSize: 26 * root.u; color: "#505050"
                               text: !modelData.running ? "paused, " + root.coarse(modelData.left) + " left"
                                   : root.leftOf(modelData) <= 0 ? "done " + root.ago(root.leftOf(modelData))
                                   : root.coarse(root.leftOf(modelData)) + " left, ready " + Qt.formatTime(new Date(modelData.endAt), "hh:mm") }
                    }
                    Row {
                        id: buttons
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 12 * root.u
                        Button { visible: root.leftOf(modelData) > 0; size: 26; width: 150 * root.u
                                 label: modelData.running ? "Pause" : "Start"
                                 onTapped: root.timerChange(modelData.running ? "pause" : "start", { id: modelData.id }) }
                        Button { size: 26; width: 150 * root.u; label: "Remove"; onTapped: root.timerChange("remove", { id: modelData.id }) }
                    }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1 * root.u; color: "#b0b0b0" }
                }
            }
            Button { label: "Done"; strong: true; width: parent.width; onTapped: root.timersOpen = false }
        }
    }

    // a tapped duration: what the timer will be, and Start
    Item {
        visible: !!root.offer
        anchors.fill: parent
        MouseArea { anchors.fill: parent; onClicked: root.offer = null }
        Rectangle {
            anchors.centerIn: parent
            width: 700 * root.u; height: offerColumn.height + 64 * root.u
            color: "white"; border.width: 4 * root.u; border.color: "black"; radius: 16 * root.u
            MouseArea { anchors.fill: parent }
            Column {
                id: offerColumn
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 32 * root.u }
                spacing: 20 * root.u
                Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; font.pixelSize: 64 * root.u; font.bold: true; color: "black"
                       text: root.offer ? root.seconds(root.offer.seconds) : "" }
                Text { textFormat: Text.PlainText; visible: !!root.offer && root.offer.upto > 0; anchors.horizontalCenter: parent.horizontalCenter
                       font.pixelSize: 26 * root.u; color: "#505050"
                       text: root.offer && root.offer.upto ? "the recipe says up to " + root.seconds(root.offer.upto) : "" }
                Text { textFormat: Text.PlainText; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                       font.pixelSize: 28 * root.u; color: "black"; text: root.offer ? root.offer.name : "" }
                Row {
                    spacing: 14 * root.u
                    Button { label: "Cancel"; size: 28; width: (offerColumn.width - 14 * root.u) / 2; onTapped: root.offer = null }
                    Button { label: "Start timer"; strong: true; size: 28; width: (offerColumn.width - 14 * root.u) / 2; onTapped: root.startOffered() }
                }
            }
        }
    }

    // a timer ended: a card over everything, black and white in turn three times, then steady until OK
    Rectangle {
        id: alertCard
        visible: !!root.alerting
        anchors.fill: parent
        readonly property bool dark: root.flashes > 0 && root.flashes % 2 === 0
        color: dark ? "black" : "white"
        MouseArea { anchors.fill: parent }
        Column {
            anchors.centerIn: parent
            width: parent.width - 120 * root.u
            spacing: 36 * root.u
            Text { textFormat: Text.PlainText; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                   text: root.alerting ? root.alerting.name : ""; font.pixelSize: 48 * root.u; font.bold: true
                   color: alertCard.dark ? "white" : "black" }
            Text { textFormat: Text.PlainText; width: parent.width; horizontalAlignment: Text.AlignHCenter
                   text: root.alerting ? "Time is up, " + root.ago(root.leftOf(root.alerting)) : ""
                   font.pixelSize: 40 * root.u; color: alertCard.dark ? "white" : "black" }
            Button { anchors.horizontalCenter: parent.horizontalCenter; label: "OK"; strong: !alertCard.dark; size: 40
                     width: 360 * root.u; height: 120 * root.u; onTapped: root.dismissAlert() }
        }
    }

    // ---------- settings: three choices ----------
    Rectangle {
        visible: root.choosing
        anchors { top: header.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        color: "white"
        MouseArea { anchors.fill: parent }           // taps do not reach the list underneath
        Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 3 * u; color: "black" }
        Column {
            anchors { fill: parent; margins: 28 * u; topMargin: 48 * u }
            spacing: 56 * u
            Text { textFormat: Text.PlainText; text: "Settings"; font.pixelSize: 40 * u; font.bold: true; color: "black" }
            Choice { question: "Ticked grocery items"; first: "Stay in place"; second: "Go to the bottom"
                     secondChosen: root.tickedLast; onPicked: (second) => root.choose("tickedLast", second) }
            Choice { question: "Long lists"; first: "Pages"; second: "Scroll"
                     secondChosen: root.scrolling; onPicked: (second) => root.choose("scrolling", second) }
            Column {
                width: parent.width
                spacing: 12 * u
                Choice { question: "Keep the screen on while a timer runs"; first: "No"; second: "Yes"; active: root.awakeMod !== "no"
                         secondChosen: root.awakeTimers; onPicked: (second) => root.choose("awakeTimers", second) }
                Text { textFormat: Text.PlainText; visible: root.awakeMod === "no"; width: parent.width; wrapMode: Text.Wrap
                       font.pixelSize: 24 * u; color: "#707070"
                       text: "Needs Keep awake. Install it from the server's page: your tablet, Tools." }
            }
            Text { textFormat: Text.PlainText; visible: !root.store; width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 24 * u; color: "#707070"
                   text: "These choices last until the app closes. To keep them, set tickedLast, scrolling and awakeTimers in config.qml." }
            Button { label: "Done"; strong: true; width: parent.width; onTapped: root.choosing = false }
            Text { textFormat: Text.PlainText; text: "rMPaprika " + root.appVersion; font.pixelSize: 24 * u; color: "#707070" }
        }
    }

    // ---------- the keyboard: it types into the add box above the list, or into the boxes of the item it edits ----------
    Rectangle {
        id: keyboard
        visible: root.typing
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
        // a recipe's line is edited in a box above the keys; the Edit sheet's fields (notes, times) are edited in place
        readonly property bool line: !!root.recEdit && (root.recEdit.field === "ingredient" || root.recEdit.field === "step")
        height: 532 * u + (boxRow.visible ? boxRow.height + 12 * u : 0)
        color: "white"
        readonly property real inner: width - 40 * u
        // a plain layout: the letters, then the figures and signs a recipe or a list uses
        readonly property var letters: [["q","w","e","r","t","y","u","i","o","p"],
                                        ["a","s","d","f","g","h","j","k","l","'"],
                                        ["z","x","c","v","b","n","m",",",".","-"]]
        readonly property var others:  [["1","2","3","4","5","6","7","8","9","0"],
                                        ["-","/","&","(",")","%","'","\"","@","*"],
                                        [".",",",":",";","½","¼","¾","+","!","?"]]
        readonly property var layout: root.symbols ? others : letters
        // a second button in the bottom row: Delete item, or Remove line for a recipe's line
        readonly property bool wide: !!root.editing || (!!root.recEdit && (root.recEdit.field === "ingredient" || root.recEdit.field === "step"))
        MouseArea { anchors.fill: parent }           // taps between keys do not reach the list
        Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 3 * u; color: "black" }
        Column {
            anchors { fill: parent; margins: 20 * u }
            spacing: 12 * u

            // editing: the item's name, and its quantity in the pantry
            Row {
                id: boxRow
                visible: !!root.editing || keyboard.line
                spacing: 8 * u
                Field { visible: !keyboard.line; value: root.typed; active: root.field === "name"
                        hint: "Name"; onTapped: root.field = "name"
                        width: keyboard.inner - (qtyField.visible ? qtyField.width + 8 * u : 0) }
                TextBox { visible: keyboard.line; width: keyboard.inner; value: root.typed; active: true
                          hint: root.recEdit ? root.recEdit.label : ""
                          // the whole line in view while there is room: the space above the keys, less a strip of the recipe
                          maxHeight: root.height - (header.y + header.height) - 532 * root.u - 140 * root.u }
                Field { id: qtyField; visible: !!root.editing && root.currentKey === "pantry"; width: 260 * u; caretHere: false
                        value: root.typedQty; active: root.field === "qty"; hint: "Quantity"; onTapped: root.field = "qty" }
            }

            // keys
            Repeater {
                model: keyboard.layout
                Row {
                    spacing: 8 * root.u
                    property var keys: modelData
                    Repeater {
                        model: keys
                        Button { width: (keyboard.inner - 9 * 8 * root.u) / 10; size: 34
                                 label: root.shift ? modelData.toUpperCase() : modelData
                                 onTapped: root.press(label) }
                    }
                }
            }
            Row {
                spacing: 8 * root.u
                Button { label: "Shift"; size: 26; strong: root.shift; width: 150 * root.u; onTapped: root.shift = !root.shift }
                Button { label: root.symbols ? "abc" : "123"; size: 26; width: 120 * root.u; onTapped: root.symbols = !root.symbols }
                Button { label: "space"; size: 26; width: keyboard.inner - 622 * root.u; onTapped: root.press(" ") }
                Button { label: "Enter"; size: 26; width: 150 * root.u; onTapped: root.enter() }
                Button { label: "Backspace"; size: 24; width: 170 * root.u; onTapped: root.backspace() }
            }

            // bottom row
            Row {
                spacing: 8 * root.u
                Button { label: root.editing || root.recEdit || root.scaleTyping ? "Cancel" : root.searching ? "Clear" : "Done"; size: 28
                         width: (keyboard.wide ? 220 : 300) * root.u
                         onTapped: root.searching ? root.clearSearch() : root.closeKeyboard() }
                Button { visible: keyboard.wide; size: 28; width: 330 * root.u; strong: root.confirmDelete
                         label: root.confirmDelete ? "Tap again to " + (root.recEdit ? "remove" : "delete") : root.recEdit ? "Remove line" : "Delete item"
                         onTapped: root.recEdit ? root.removeLine() : root.deleteEdited() }
                Button { size: 28; strong: !root.confirmDelete
                         width: keyboard.inner - (keyboard.wide ? 566 : 308) * root.u
                         label: root.recEdit ? "Save to Paprika" : root.editing ? "Save" : root.scaleTyping ? "Scale by " + (root.typed || "...") : root.searching ? "Search" : "Add to " + (root.section ? root.section.title : "list")
                         onTapped: root.recEdit ? root.saveRecEdit() : root.editing ? root.saveEdit() : root.scaleTyping ? root.applyTypedScale() : root.searching ? (root.search(), root.closeKeyboard()) : root.addTyped() }
            }
        }
    }
}

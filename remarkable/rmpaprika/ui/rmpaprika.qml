// rMPaprika: the Paprika pantry and grocery lists on the reMarkable, as an AppLoad app.
//
// The app holds no data and no rules. It draws what the rMPaprika Server on your server sends
// (GET /api/state), sends each change back (POST /api/toggle, /api/move, /api/remove, /api/add,
// /api/write, /api/edit, /api/delete, /api/review)
// and keeps one request open so that changes made on a phone show up by themselves
// (long polling: GET /api/state?version=V&wait=25).
//
// The address and token are read from /home/root/.config/rmpaprika/config.qml (see
// config.example.qml). The two choices on the settings screen are kept in settings.conf
// next to it, when the reMarkable's Qt offers a settings store; otherwise they last until the
// app closes and config.qml decides what it starts with.
// Made for e-ink: no animations; long lists are split into pages unless scrolling is chosen.
import QtQuick 2.5

Rectangle {
    id: root
    anchors.fill: parent
    color: "white"

    signal close
    function unloading() {
        alive = false;
        if (pollXhr) pollXhr.abort();
    }

    // ---------- settings and state ----------
    readonly property string configPath: "file:///home/root/.config/rmpaprika/config.qml"
    readonly property real u: width / 954            // one unit = one pixel on the Paper Pro Move
    property var config: null
    property bool alive: true
    property var pollXhr: null

    property var sections: []                        // as sent by the server
    property string version: ""
    property string currentKey: "pantry"             // which tab is open
    property int page: 0
    property string problem: ""                      // shown in the header when not empty
    property bool sending: false
    property real pausedUntil: 0
    property bool typing: false                      // the add-item keyboard is open
    property string typed: ""
    property bool shift: false
    property bool symbols: false
    property bool tickedLast: false                  // false: a ticked item stays where it is
    property bool scrolling: false                   // false: long lists are split into pages
    property bool choosing: false                    // the settings screen is open
    property var outbox: []                          // changes not yet confirmed by the server, oldest first
    property bool busy: false                        // one of them is on its way
    property bool offline: false
    property var editing: null                       // { uid } while the keyboard edits an existing item
    property string field: "name"                    // which box the keys type into: "name" or "qty"
    property string typedQty: ""
    property bool confirmDelete: false
    property bool penMode: false                     // add by writing instead of typing
    property var store: null                         // keeps the two choices between launches, if available
    property bool confirmRemove: false               // "Remove" was tapped once; a second tap deletes
    property bool checking: false                    // a "check Paprika now" request is on its way

    readonly property var section: {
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
            items.sort(function (a, b) {             // reviews keep their place; the rest by name
                var ra = a.uid.indexOf("review:") === 0, rb = b.uid.indexOf("review:") === 0;
                if (ra || rb) return 0;
                if (root.tickedLast && !!a.checked !== !!b.checked) return a.checked ? 1 : -1;
                return a.text.toLowerCase().localeCompare(b.text.toLowerCase());
            });
            for (var i = 0; i < items.length; i++) {
                var it = items[i];
                out.push({ kind: it.uid.indexOf("review:") === 0 ? "review" : "item", uid: it.uid,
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
        if (!found && sections.length) { currentKey = sections[0].key; page = 0; }
    }

    function call(method, path, body, seconds, done) {
        var xhr = new XMLHttpRequest();
        var finished = false;
        var guard = Qt.createQmlObject("import QtQuick 2.5; Timer { repeat: false }", root);
        guard.interval = seconds * 1000;
        guard.triggered.connect(function () {
            if (finished) return;
            finished = true;
            xhr.abort();
            guard.destroy();
            done(0, null);
        });
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || finished) return;
            finished = true;
            guard.stop();
            guard.destroy();
            var data = null;
            try { data = JSON.parse(xhr.responseText); } catch (e) {}
            done(xhr.status, data);
        };
        xhr.open(method, config.url + path);
        xhr.setRequestHeader("Authorization", "Bearer " + config.token);
        if (body) xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(body ? JSON.stringify(body) : undefined);
        guard.start();
        return xhr;
    }

    function explain(status, data) {
        if (status === 401) return "The server refused the token. Check config.qml.";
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
                problem = "";
                if (!outbox.length) take(data);
                poll();
                pump();
            } else {
                if (status === 0) offline = true;
                problem = explain(status, data);
                again.start();
            }
        });
    }
    Timer { id: again; interval: 5000; repeat: false; onTriggered: root.poll() }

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
        var a = store.value("tickedLast"), b = store.value("scrolling");
        if (a !== undefined) tickedLast = (a === true || a === "true");
        if (b !== undefined) scrolling = (b === true || b === "true");
        var c = store.value("penMode");
        if (c !== undefined) penMode = (c === true || c === "true");
    }
    function choose(name, value) {
        if (name === "tickedLast") tickedLast = value; else scrolling = value;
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
    onCurrentKeyChanged: confirmRemove = false
    function review(uid, accept) { post("/api/review", { list: currentKey, id: uid.slice(7), accept: accept }); }
    function closeKeyboard() {
        typing = false; typed = ""; typedQty = ""; field = "name"; editing = null
        shift = false; symbols = false; confirmDelete = false
    }
    function press(ch) {
        if (field === "qty") typedQty += ch; else typed += ch;
        shift = false;
    }
    function backspace() {
        if (field === "qty") typedQty = typedQty.slice(0, -1); else typed = typed.slice(0, -1);
    }
    function addTyped() {
        var name = typed.trim();
        closeKeyboard();
        if (name) post("/api/add", { list: currentKey, name: name });
    }
    function openEdit(row) {                         // long press on an item
        closeKeyboard();
        editing = { uid: row.uid };
        typed = row.text;
        typedQty = row.detail;
        penMode = false;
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
    function sendWriting(strokes) {                  // pen strokes, scaled to the 226 dpi the server tells MyScript
        var k = 226 / (264 * u), out = [];
        for (var i = 0; i < strokes.length; i++) {
            var line = [];
            for (var j = 0; j < strokes[i].length; j++) line.push([strokes[i][j][0] * k, strokes[i][j][1] * k, 0.5]);
            if (line.length) out.push(line);
        }
        closeKeyboard();
        if (out.length) post("/api/write", { list: currentKey, strokes: out });
    }
    function tabLabel(sec) {                         // a list shows how many items are still to buy
        if (sec.kind !== "list") return sec.title;
        var n = 0;
        for (var g = 0; g < sec.groups.length; g++)
            for (var i = 0; i < sec.groups[g].items.length; i++) {
                var it = sec.groups[g].items[i];
                if (!it.checked && it.uid.indexOf("review:") !== 0) n++;
            }
        return n ? sec.title + "  " + n : sec.title;
    }

    Component.onCompleted: {
        var component = Qt.createComponent(configPath);
        if (component.status !== Component.Ready) {
            problem = "Settings file missing or broken: /home/root/.config/rmpaprika/config.qml";
            return;
        }
        config = component.createObject(root);
        if (!config || !config.url || !config.token) { problem = "config.qml needs both url and token"; return; }
        tickedLast = config.tickedLast === true;
        scrolling = config.scrolling === true;
        openStore();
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
        Text { id: caption; anchors.centerIn: parent; text: button.label; color: button.strong ? "white" : "black"
               font.pixelSize: button.size * root.u; font.bold: button.strong }
        MouseArea { anchors.fill: parent; onClicked: button.tapped() }
    }

    component IconButton: Item {
        id: iconButton
        property string icon: ""
        signal tapped
        width: 84 * root.u; height: 84 * root.u
        Image { anchors.centerIn: parent; width: 52 * root.u; height: 52 * root.u
                source: "icons/" + iconButton.icon + ".png"; smooth: true; mipmap: true }
        MouseArea { anchors.fill: parent; onClicked: iconButton.tapped() }
    }
    component Choice: Column {                       // a question with two answers, one of them black
        id: choice
        property string question: ""
        property string first: ""
        property string second: ""
        property bool secondChosen: false
        signal picked(bool second)
        width: parent ? parent.width : 0
        spacing: 16 * root.u
        Text { text: choice.question; font.pixelSize: 30 * root.u; font.bold: true; color: "black" }
        Row {
            spacing: 14 * root.u
            Button { label: choice.first; strong: !choice.secondChosen; width: (choice.width - 14 * root.u) / 2
                     onTapped: choice.picked(false) }
            Button { label: choice.second; strong: choice.secondChosen; width: (choice.width - 14 * root.u) / 2
                     onTapped: choice.picked(true) }
        }
    }

    // ---------- header ----------
    Item {
        id: header
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 28 * u }
        height: 96 * u
        Text { id: title; anchors.verticalCenter: parent.verticalCenter; text: "rMPaprika"
               font.pixelSize: 46 * u; font.bold: true; color: "black" }
        Text { anchors { left: title.right; right: icons.left; verticalCenter: parent.verticalCenter; margins: 20 * u }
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
            Repeater {
                model: root.sections
                Button { label: root.tabLabel(modelData); strong: modelData.key === root.currentKey; size: 30
                         onTapped: { root.currentKey = modelData.key; root.page = 0; } }
            }
        }
    }
    Rectangle { id: rule; anchors { top: tabs.bottom; left: parent.left; right: parent.right }
                height: 3 * u; color: "black" }

    // ---------- move and remove: always in the same place, so the list never jumps ----------
    Item {
        id: actions
        anchors { top: rule.bottom; left: parent.left; right: parent.right; margins: 28 * u }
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
                    Text { anchors.centerIn: parent; font.pixelSize: 26 * u; color: "#909090"
                           text: root.currentKey === "pantry" ? "Tick what you ran out of" : "Tick what is in the cart" } }
    }

    // ---------- the list, one page at a time ----------
    Item {
        id: listArea
        anchors { top: actions.bottom; bottom: footer.top; left: parent.left; right: parent.right
                  leftMargin: 28 * u; rightMargin: 28 * u; topMargin: 8 * u }
        Text { visible: root.rows.length === 0 && root.sections.length > 0; anchors.centerIn: parent
               text: root.currentKey === "pantry" ? "The pantry is empty." : "Nothing to buy."
               font.pixelSize: 32 * u; color: "black" }
        Text { visible: root.sections.length === 0 && !root.problem; anchors.centerIn: parent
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
                    Text { visible: modelData.kind === "group"; anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 12 * root.u }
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
                                Text { anchors.centerIn: parent; visible: !!(modelData.checked || modelData.dim)
                                       text: "✓"; color: "white"; font.pixelSize: 40 * root.u; font.bold: true } }
                    Text { id: detail; visible: modelData.kind === "item" && !!modelData.detail
                           anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                           width: visible ? Math.min(implicitWidth, parent.width * 0.4) : 0
                           text: modelData.detail || ""; font.pixelSize: 26 * root.u; color: "#707070"
                           elide: Text.ElideRight; horizontalAlignment: Text.AlignRight }
                    Text { id: name; visible: modelData.kind !== "group"
                           anchors { left: parent.left; leftMargin: (modelData.kind === "item" ? 76 : 0) * root.u
                                     right: modelData.kind === "review" ? reviewButtons.left : detail.left
                                     rightMargin: 16 * root.u; verticalCenter: parent.verticalCenter }
                           text: modelData.kind === "group" ? "" : modelData.text
                           font.pixelSize: 34 * root.u; elide: Text.ElideRight
                           font.strikeout: !!modelData.checked
                           color: (modelData.dim || modelData.checked) ? "#707070" : "black" }
                    MouseArea { anchors.fill: parent; enabled: modelData.kind === "item"
                                onClicked: root.toggle(modelData.uid); onPressAndHold: root.openEdit(modelData) }
                    // a handwritten line the server could not read with confidence
                    Row { id: reviewButtons; visible: modelData.kind === "review"; spacing: 12 * root.u
                          anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                          Button { label: "Add"; size: 26; height: 76 * root.u; onTapped: root.review(modelData.uid, true) }
                          Button { label: "Drop"; size: 26; height: 76 * root.u; onTapped: root.review(modelData.uid, false) } }
                }
            }
          }
        }
    }

    // ---------- footer: pages and adding an item ----------
    Item {
        id: footer
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 28 * u }
        height: 96 * u
        visible: !root.typing
        Row {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 14 * u
            visible: !root.scrolling && root.pageCount > 1
            Button { label: "<"; size: 34; width: 100 * root.u; opacity: root.page > 0 ? 1 : 0.3
                     onTapped: if (root.page > 0) root.page -= 1 }
            Text { anchors.verticalCenter: parent.verticalCenter; text: (root.page + 1) + " / " + root.pageCount
                   font.pixelSize: 30 * u; color: "black" }
            Button { label: ">"; size: 34; width: 100 * root.u; opacity: root.page < root.pageCount - 1 ? 1 : 0.3
                     onTapped: if (root.page < root.pageCount - 1) root.page += 1 }
        }
        Button { id: addButton; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                 visible: !!(root.section && root.section.write_in); label: "+ Add item"; strong: true
                 onTapped: { root.closeKeyboard(); root.typing = true; } }
    }

    // ---------- settings: two choices ----------
    Rectangle {
        visible: root.choosing
        anchors { top: header.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        color: "white"
        MouseArea { anchors.fill: parent }           // taps do not reach the list underneath
        Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 3 * u; color: "black" }
        Column {
            anchors { fill: parent; margins: 28 * u; topMargin: 48 * u }
            spacing: 56 * u
            Text { text: "Settings"; font.pixelSize: 40 * u; font.bold: true; color: "black" }
            Choice { question: "Ticked grocery items"; first: "Stay in place"; second: "Go to the bottom"
                     secondChosen: root.tickedLast; onPicked: (second) => root.choose("tickedLast", second) }
            Choice { question: "Long lists"; first: "Pages"; second: "Scroll"
                     secondChosen: root.scrolling; onPicked: (second) => root.choose("scrolling", second) }
            Text { visible: !root.store; width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 24 * u; color: "#707070"
                   text: "These choices last until the app closes. To keep them, set tickedLast and scrolling in config.qml." }
            Button { label: "Done"; strong: true; width: parent.width; onTapped: root.choosing = false }
        }
    }

    // ---------- the input panel: adding an item (keys or pen) and editing one ----------
    component Field: Rectangle {
        id: fieldBox
        property string value: ""
        property string hint: ""
        property bool active: false
        signal tapped
        height: 96 * root.u; radius: 10 * root.u
        border.width: (active ? 5 : 2) * root.u; border.color: "black"
        Text { anchors { fill: parent; margins: 20 * root.u } verticalAlignment: Text.AlignVCenter
               text: fieldBox.value ? fieldBox.value + (fieldBox.active ? "|" : "") : (fieldBox.active ? "|" : fieldBox.hint)
               font.pixelSize: 34 * root.u; elide: Text.ElideLeft
               color: (fieldBox.value || fieldBox.active) ? "black" : "#909090" }
        MouseArea { anchors.fill: parent; onClicked: fieldBox.tapped() }
    }
    Rectangle {
        id: keyboard
        visible: root.typing
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
        height: 640 * u
        color: "white"
        readonly property bool pen: root.penMode && !root.editing
        readonly property real inner: width - 40 * u
        readonly property var letters: [["q","w","e","r","t","y","u","i","o","p"],
                                        ["a","s","d","f","g","h","j","k","l","ñ"],
                                        ["z","x","c","v","b","n","m","á","é","í"]]
        readonly property var others:  [["1","2","3","4","5","6","7","8","9","0"],
                                        ["ó","ú","ü","-","/","&","(",")","%","'"],
                                        [".",",",":","½","¼","¾","+","#","!","?"]]
        readonly property var layout: root.symbols ? others : letters
        MouseArea { anchors.fill: parent }           // taps between keys do not reach the list
        Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 3 * u; color: "black" }
        Column {
            anchors { fill: parent; margins: 20 * u }
            spacing: 12 * u

            // top row: the text box(es), or the switch between keys and pen
            Row {
                spacing: 8 * u
                Field { visible: !keyboard.pen; value: root.typed; active: root.field === "name"
                        hint: "Name"; onTapped: root.field = "name"
                        width: keyboard.inner - (qtyField.visible ? qtyField.width + 8 * u : 0)
                                              - (modeButton.visible ? modeButton.width + 8 * u : 0) }
                Field { id: qtyField; visible: !!root.editing && root.currentKey === "pantry"; width: 260 * u
                        value: root.typedQty; active: root.field === "qty"; hint: "Quantity"; onTapped: root.field = "qty" }
                Text { visible: keyboard.pen; width: keyboard.inner - modeButton.width - 8 * u; height: 96 * u
                       verticalAlignment: Text.AlignVCenter; text: "Write one item on the line"
                       font.pixelSize: 30 * u; color: "black" }
                Button { id: modeButton; visible: !root.editing; height: 96 * root.u; size: 26; width: 170 * root.u
                         label: root.penMode ? "Keys" : "Pen"
                         onTapped: { root.penMode = !root.penMode; if (root.store) root.store.setValue("penMode", root.penMode); } }
            }

            // keys
            Repeater {
                model: keyboard.pen ? [] : keyboard.layout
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
                visible: !keyboard.pen
                spacing: 8 * root.u
                Button { label: "Shift"; size: 26; strong: root.shift; width: 150 * root.u; onTapped: root.shift = !root.shift }
                Button { label: root.symbols ? "abc" : "123"; size: 26; width: 120 * root.u; onTapped: root.symbols = !root.symbols }
                Button { label: "space"; size: 26; width: keyboard.inner - 464 * root.u; onTapped: root.press(" ") }
                Button { label: "Backspace"; size: 24; width: 170 * root.u; onTapped: root.backspace() }
            }

            // pen: a box to write in; the strokes go to the server, which has them read
            Rectangle {
                id: pad
                visible: keyboard.pen
                width: keyboard.inner; height: 388 * u
                border.width: 2 * u; border.color: "black"; radius: 10 * u
                property var strokes: []
                property var fresh: []               // segments not painted yet
                property bool wipe: false
                function clear() { strokes = []; fresh = []; wipe = true; ink.requestPaint(); }
                onVisibleChanged: if (visible) clear()
                Rectangle { x: 24 * u; width: parent.width - 48 * u; y: parent.height * 0.68; height: 2 * u; color: "#b0b0b0" }
                Canvas {
                    id: ink
                    anchors.fill: parent
                    onPaint: {
                        var ctx = getContext("2d");
                        if (pad.wipe) { ctx.clearRect(0, 0, width, height); pad.wipe = false; }
                        ctx.lineWidth = 4 * root.u; ctx.lineCap = "round"; ctx.strokeStyle = "black";
                        for (var i = 0; i < pad.fresh.length; i++) {
                            var seg = pad.fresh[i];
                            ctx.beginPath(); ctx.moveTo(seg[0], seg[1]); ctx.lineTo(seg[2], seg[3]); ctx.stroke();
                        }
                        pad.fresh = [];
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    property var last: null
                    onPressed: (mouse) => { pad.strokes.push([[mouse.x, mouse.y]]); last = [mouse.x, mouse.y]; }
                    onPositionChanged: (mouse) => {
                        if (!last) return;
                        pad.strokes[pad.strokes.length - 1].push([mouse.x, mouse.y]);
                        pad.fresh.push([last[0], last[1], mouse.x, mouse.y]);
                        last = [mouse.x, mouse.y];
                        ink.requestPaint();
                    }
                    onReleased: last = null
                }
            }

            // bottom row
            Row {
                spacing: 8 * root.u
                Button { label: "Cancel"; size: 28; width: (root.editing || keyboard.pen ? 220 : 300) * root.u
                         onTapped: root.closeKeyboard() }
                Button { visible: keyboard.pen; label: "Clear"; size: 28; width: 220 * root.u; onTapped: pad.clear() }
                Button { visible: !!root.editing; size: 28; width: 330 * root.u; strong: root.confirmDelete
                         label: root.confirmDelete ? "Tap again to delete" : "Delete item"; onTapped: root.deleteEdited() }
                Button { size: 28; strong: !root.confirmDelete
                         width: keyboard.inner - (root.editing ? 566 : (keyboard.pen ? 456 : 308)) * root.u
                         label: root.editing ? "Save" : "Add to " + (root.section ? root.section.title : "list")
                         onTapped: root.editing ? root.saveEdit() : (keyboard.pen ? root.sendWriting(pad.strokes) : root.addTyped()) }
            }
        }
    }
}

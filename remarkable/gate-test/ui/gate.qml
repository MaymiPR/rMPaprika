// Gate test for rmPaprika: can a plain AppLoad app (QML only, no backend) read its
// settings file and talk to the server (rmfakecloud-rs)? It runs four checks and prints
// the result of each. Nothing is changed on your server; every request is a read.
import QtQuick 2.5

Rectangle {
    id: root
    anchors.fill: parent
    color: "white"

    signal close
    function unloading() {}

    readonly property string configPath: "file:///home/root/.config/rmpaprika/config.qml"
    property var config: null
    property var lines: []
    property real startedAt: 0

    function say(text) {
        var copy = lines.slice();
        copy.push(text);
        lines = copy;
    }

    function request(path, withToken, seconds, done) {
        var xhr = new XMLHttpRequest();
        var finished = false;
        var began = Date.now();
        var guard = Qt.createQmlObject("import QtQuick 2.5; Timer { repeat: false }", root);
        guard.interval = seconds * 1000;
        guard.triggered.connect(function () {
            if (finished) return;
            finished = true;
            xhr.abort();
            done(0, "no answer after " + seconds + " s", Date.now() - began);
        });
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || finished) return;
            finished = true;
            guard.stop();
            guard.destroy();
            done(xhr.status, xhr.responseText, Date.now() - began);
        };
        xhr.open("GET", config.url + path);
        if (withToken) xhr.setRequestHeader("Authorization", "Bearer " + config.token);
        xhr.send();
        guard.start();
    }

    function run() {
        lines = [];
        config = null;
        say("1. Settings file");
        var component = Qt.createComponent(configPath);
        if (component.status !== Component.Ready) {
            say("   FAILED: " + component.errorString());
            return;
        }
        config = component.createObject(root);
        if (!config || !config.url || !config.token) {
            say("   FAILED: the file needs both url and token");
            return;
        }
        say("   OK: address ends in ..." + config.url.slice(-12) + ", token has " + config.token.length + " characters");

        say("2. Reach the server (no login)");
        request("/api/health", false, 15, function (status, body, ms) {
            if (status !== 200) { say("   FAILED: status " + status + " " + body.slice(0, 120)); return; }
            say("   OK in " + ms + " ms: " + body.slice(0, 60));

            say("3. Read the lists (with the token)");
            request("/api/state", true, 15, function (status, body, ms) {
                if (status !== 200) { say("   FAILED: status " + status + " " + body.slice(0, 120)); return; }
                var state;
                try { state = JSON.parse(body); } catch (e) { say("   FAILED: not JSON: " + body.slice(0, 80)); return; }
                var sections = state.sections || [];
                var items = 0;
                for (var i = 0; i < sections.length; i++) items += (sections[i].items || []).length;
                say("   OK in " + ms + " ms: " + sections.length + " sections, " + items + " items");

                say("4. Wait for changes (long poll, 5 s)");
                request("/api/state?version=" + encodeURIComponent(state.version) + "&wait=5", true, 20, function (status, body, ms) {
                    if (status !== 200) { say("   FAILED: status " + status + " " + body.slice(0, 120)); return; }
                    say("   OK: answered after " + ms + " ms");
                    say("");
                    say("GATE PASSED");
                });
            });
        });
    }

    Component.onCompleted: run()

    Column {
        anchors.fill: parent
        anchors.margins: 40
        spacing: 24

        Text { textFormat: Text.PlainText; text: "rmPaprika gate test"; font.pixelSize: 44; font.bold: true; color: "black" }

        Text {
            textFormat: Text.PlainText
            width: parent.width
            text: root.lines.join("\n")
            font.pixelSize: 28
            color: "black"
            wrapMode: Text.Wrap
        }

        Row {
            spacing: 24
            Rectangle {
                width: 240; height: 90; border.width: 3; border.color: "black"; color: "white"
                Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "Run again"; font.pixelSize: 28; color: "black" }
                MouseArea { anchors.fill: parent; onClicked: root.run() }
            }
            Rectangle {
                width: 240; height: 90; border.width: 3; border.color: "black"; color: "white"
                Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "Close"; font.pixelSize: 28; color: "black" }
                MouseArea { anchors.fill: parent; onClicked: root.close() }
            }
        }
    }
}

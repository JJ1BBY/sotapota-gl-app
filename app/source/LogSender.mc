import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.WatchUi;

// Sends the unsent visit-log entries through the phone (Garmin Connect app) to the
// receiver set in the properties logUrl / logToken (see tools/logsheet/README.md).
// One chunk (up to 50 entries) per request; the receiver answers {"ok": true, "upTo": seq}.
(:send)
module LogSender {
    var status as String = "";
    var busy as Boolean = false;
    var _upTo as Number = 0;

    function setting(key as String) as String {
        try {
            var v = Properties.getValue(key);
            if (v == null) { return ""; }
            var t = (v as Object).toString();
            return t;
        } catch (e) {
            return "";
        }
    }

    function start() as Void {
        if (busy) { return; }
        if (setting("logUrl").equals("")) {
            status = "no URL set";
            WatchUi.requestUpdate();
            return;
        }
        if (VisitLog.unsent() == 0) {
            status = "all sent";
            WatchUi.requestUpdate();
            return;
        }
        sendNext();
    }

    function sendNext() as Void {
        var b = VisitLog.batch();
        if (b == null) {
            busy = false;
            status = "all sent";
            WatchUi.requestUpdate();
            return;
        }
        var entries = b[1] as Array;
        _upTo = (b[0] as Number) + entries.size();
        busy = true;
        status = "sending " + VisitLog.unsent().toString();
        WatchUi.requestUpdate();
        Communications.makeWebRequest(
            setting("logUrl"),
            {"token" => setting("logToken"), "id" => VisitLog.id(), "entries" => entries},
            {
                :method => Communications.HTTP_REQUEST_METHOD_POST,
                :headers => {"Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON},
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
            },
            new Lang.Method(LogSender, :onReply)
        );
    }

    function onReply(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary && data["ok"] == true) {
            var up = data["upTo"];
            VisitLog.markSent(up instanceof Number ? up : _upTo);
            sendNext();
            return;
        }
        busy = false;
        var why = "";
        if (data instanceof Dictionary) {
            var err = data["error"];
            if (err != null) { why = " " + (err as Object).toString(); }
        }
        status = "error " + code.toString() + why;
        WatchUi.requestUpdate();
    }
}

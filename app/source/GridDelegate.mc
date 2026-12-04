import Toybox.Lang;
import Toybox.WatchUi;

// Buttons: GPS or DOWN = next page (summary -> SOTA -> POTA), UP = previous page,
// BACK = back to the summary (from the summary it leaves the app).
// On the log page DOWN / UP scroll the log first; MENU (hold UP) opens Send / Clear
// (store build without sending: MENU asks to clear the log).
class GridDelegate extends WatchUi.BehaviorDelegate {
    private var _view as GridView;

    function initialize(view as GridView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onSelect() as Boolean { _view.turn(1); return true; }

    function onNextPage() as Boolean { _view.turn(1); return true; }

    function onPreviousPage() as Boolean { _view.turn(-1); return true; }

    function onBack() as Boolean { return _view.home(); }

    function onMenu() as Boolean {
        if (!_view.onLogPage()) { return false; }
        logMenu();
        return true;
    }

    // with sending (:send, the default build): a menu with Send and Clear log
    (:send)
    private function logMenu() as Void {
        var menu = new WatchUi.Menu2({:title => "Log"});
        menu.addItem(new WatchUi.MenuItem("Send", VisitLog.unsent().toString() + " unsent", :send, null));
        menu.addItem(new WatchUi.MenuItem("Clear log", null, :clear, null));
        WatchUi.pushView(menu, new LogMenuDelegate(_view), WatchUi.SLIDE_IMMEDIATE);
    }

    // without sending (store build, app/store.jungle): straight to "Clear log?"
    (:nosend)
    private function logMenu() as Void {
        WatchUi.pushView(new WatchUi.Confirmation("Clear log?"), new ClearLogDelegate(_view), WatchUi.SLIDE_IMMEDIATE);
    }
}

(:send)
class LogMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _view as GridView;

    function initialize(view as GridView) {
        Menu2InputDelegate.initialize();
        _view = view;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        if (item.getId() == :send) {
            LogSender.start();
        } else {
            WatchUi.pushView(new WatchUi.Confirmation("Clear log?"), new ClearLogDelegate(_view), WatchUi.SLIDE_IMMEDIATE);
        }
    }
}

class ClearLogDelegate extends WatchUi.ConfirmationDelegate {
    private var _view as GridView;

    function initialize(view as GridView) {
        ConfirmationDelegate.initialize();
        _view = view;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) { _view.clearLog(); }
        return true;
    }
}

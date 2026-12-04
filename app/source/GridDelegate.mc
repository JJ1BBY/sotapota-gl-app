import Toybox.Lang;
import Toybox.WatchUi;

// Buttons: GPS or DOWN = next page (summary -> SOTA -> POTA), UP = previous page,
// BACK = back to the summary (from the summary it leaves the app).
// On the log page DOWN / UP scroll the log first; MENU (hold UP) asks to clear it.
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
        WatchUi.pushView(new WatchUi.Confirmation("Clear log?"), new ClearLogDelegate(_view), WatchUi.SLIDE_IMMEDIATE);
        return true;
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

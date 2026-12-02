import Toybox.Lang;
import Toybox.WatchUi;

// Buttons: GPS or DOWN = next page (summary -> SOTA -> POTA), UP = previous page,
// BACK = back to the summary (from the summary it leaves the app).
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
}

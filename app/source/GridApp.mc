import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class GridApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var v = new GridView();
        return [v, new GridDelegate(v)];
    }
}

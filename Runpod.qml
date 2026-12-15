import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Runpod.js" as Runpod

// A Runpod account from the Omarchy bar. The icon sits on the bar alone (or
// with the spend rate while pods run, or the balance, by barLabel), and it
// turns the urgent colour when the balance is low or a pod has failed.
//
// The panel looks like Omarchy's own (hero, rule, sections of rows, the
// theme's colours) and speaks the console's language. It opens on an
// overview: balance, spend rate and how long the balance lasts, then Pods,
// Serverless and Storage in the order of the console's sidebar, and, while
// nothing runs, the common GPUs. The chart button in the corner (or b) opens the
// Billing page: this month's totals and each pod's, and the last 30 days by
// day. Enter or a click on any row (a pod, an endpoint, a volume or a GPU)
// opens a page of its own; Esc or Backspace comes back.
//
// Every call goes through bin/runpod. It only reads, unless allowActions is
// on: then a pod can be stopped or started, one at a time, after a yes.
Panel {
  id: root

  moduleName: "yamz8.runpod"
  ipcTarget: "yamz8.runpod"

  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/runpod")).replace(/^file:\/\//, ""))
  // bin/runpod caps each runpodctl answer at 1 MiB; anything this long was cut.
  readonly property int maxBytes: 4 * 1024 * 1024
  // The console page each part of the panel stands for, as its sidebar names
  // them. With no pods, the console's own Pods page goes on to Deploy.
  readonly property string homeUrl: "https://console.runpod.io/"
  readonly property string podsUrl: "https://console.runpod.io/pods"
  readonly property string serverlessUrl: "https://console.runpod.io/serverless"
  readonly property string billingUrl: "https://console.runpod.io/user/billing"
  readonly property string deployUrl: "https://console.runpod.io/deploy"
  readonly property string storageUrl: "https://console.runpod.io/user/storage"
  readonly property string endpointUrl: "https://console.runpod.io/serverless/user/endpoint/"

  readonly property int refreshMinutes: Math.max(0, Math.min(120, Math.round(Number(setting("refreshMinutes", 5)) || 0)))
  readonly property int lowBalance: Math.max(0, Math.min(10000, Math.round(Number(setting("lowBalance", 5)) || 0)))
  readonly property string barMode: String(setting("barLabel", "Icon"))
  // Stop and start, off unless turned on: they need an API key that may
  // change pods, and they cost or save money.
  readonly property bool allowActions: String(setting("allowActions", false)) === "true"

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color warning: Commons.Color.warning
  readonly property color accent: Commons.Color.accent
  readonly property color surface: Commons.Color.popups.background
  // Secondary text: part of the way from the text colour to the panel's
  // background, so it stays lighter than the values on light themes too.
  readonly property color dim: Util.mix(root.foreground, root.surface, 0.42)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // The colours of what money went to, in the order the console lists it:
  // pods in the theme's accent, serverless in the text colour, storage in a
  // pale accent. Every chart that splits by kind has the legend beside it,
  // with the amounts, so no part is told by colour alone.
  readonly property var kindColors: [root.accent, Util.mix(root.foreground, root.surface, 0.25), Util.mix(root.accent, root.surface, 0.62)]
  readonly property var kindKeys: ["part.pods", "part.serverless", "part.storage"]

  // Rows reach past the text column by this much on each side, into the
  // panel's padding, so a row's highlight has room while every name, label
  // and section header starts on one edge.
  readonly property real gutter: Style.space(8)
  // The usage gauges: their size and gap in a list, and the share at which
  // one turns the accent colour.
  readonly property real gaugeSize: Style.space(32)
  readonly property real gaugeGap: Style.space(10)
  // Every page's LAST 30 DAYS chart: the same height, under the header.
  readonly property real chartHeight: Style.space(44)
  readonly property int busyPercent: 85
  readonly property real sectionGap: Style.space(16)

  // Material Design glyphs from the Nerd Font, as the built-in panels use.
  readonly property string glyphOpen: "\u{F03CC}"
  readonly property string glyphDot: "\u{F0765}"
  readonly property string glyphDotOff: "\u{F0766}"
  readonly property string glyphEndpoint: "\u{F0163}"
  readonly property string glyphWarning: "\u{F0026}"
  readonly property string glyphVolume: "\u{F01BC}"
  readonly property string glyphStop: "\u{F04DB}"
  readonly property string glyphStart: "\u{F040A}"
  readonly property string glyphBilling: "\u{F0128}"
  readonly property string glyphBack: Commons.I18n.rightToLeft ? "\u{F0054}" : "\u{F004D}"
  readonly property string glyphCpu: "\u{F035B}"
  readonly property string glyphGpu: "\u{F08AE}"
  readonly property string glyphMemory: "\u{F061A}"
  readonly property string glyphVram: "\u{F0FB2}"
  readonly property string glyphMore: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"

  property var account: null
  property string errorCode: ""
  property real loadedAt: 0
  readonly property var summary: Runpod.summarize(root.account, root.lowBalance)
  readonly property bool loaded: root.account !== null
  readonly property var pods: root.loaded && root.summary.pods ? root.summary.pods : []
  readonly property var endpoints: root.loaded && root.summary.endpoints ? root.summary.endpoints : []
  readonly property var volumes: root.loaded && root.summary.volumes ? root.summary.volumes : []
  readonly property var month: root.loaded ? root.summary.month : null
  // The last 30 days, today last: what every chart draws.
  readonly property var recent: root.loaded ? root.summary.recent : null
  readonly property bool busy: request.running
  // A list that failed to load still shows its section, to say so.
  readonly property bool podsFailed: root.loaded && root.summary.pods === null
  readonly property bool endpointsFailed: root.loaded && root.summary.endpoints === null
  readonly property bool volumesFailed: root.loaded && root.summary.volumesFailed
  readonly property bool showPods: root.pods.length > 0 || root.podsFailed
  readonly property bool showEndpoints: root.endpoints.length > 0 || root.endpointsFailed
  readonly property bool showVolumes: root.volumes.length > 0 || root.volumesFailed
  readonly property bool showSpent: root.loaded && root.summary.spentMonth !== null
  // GPU prices help in choosing what to start, so they show while nothing
  // runs; with pods up the overview is about those instead.
  readonly property bool showGpus: root.loaded && root.summary.gpus.length > 0 && root.summary.runningPods === 0
  // Nothing below the headline numbers at all: say so in one line, rather
  // than end the card on a rule.
  readonly property bool showNothing: root.loaded && !root.showPods && !root.showEndpoints && !root.showVolumes && !root.showGpus

  // ── Pages ────────────────────────────────────────────────────────────
  // "" is the overview; "billing", "pod" (with pageId) and "deploy" are the
  // pages a row opens. history holds where to go back to, cursor included.
  property string page: ""
  property string pageId: ""
  property var history: []
  readonly property var pagePod: {
    if (root.page !== "pod")
      return null;
    for (var i = 0; i < root.pods.length; i++)
      if (root.pods[i].id === root.pageId)
        return root.pods[i];
    return null;
  }
  readonly property var pagePodRecent: root.pagePod ? Runpod.podMonth(root.recent, root.pagePod.id) : null
  readonly property var pageEndpoint: root.page === "endpoint" ? root.findById(root.endpoints, root.pageId) : null
  readonly property var pageVolume: root.page === "volume" ? root.findById(root.volumes, root.pageId) : null
  // This month of the endpoint or volume in view, day by day.
  readonly property var pageItemMonth: root.pageEndpoint ? Runpod.itemMonth(root.month, "serverless", root.pageEndpoint.id) : root.pageVolume ? Runpod.itemMonth(root.month, "storage", root.pageVolume.id) : null
  // And its last 30 days, for its chart.
  readonly property var pageItemRecent: root.pageEndpoint ? Runpod.itemMonth(root.recent, "serverless", root.pageEndpoint.id) : root.pageVolume ? Runpod.itemMonth(root.recent, "storage", root.pageVolume.id) : null
  readonly property string pageUrl: {
    if (root.page === "billing")
      return root.billingUrl;
    if (root.page === "pod")
      return root.podsUrl;
    if (root.page === "deploy")
      return root.deployUrl;
    // The endpoint itself; its id is checked to be Runpod's shape first.
    if (root.page === "endpoint")
      return /^[A-Za-z0-9_-]{1,40}$/.test(root.pageId) ? root.endpointUrl + root.pageId : root.serverlessUrl;
    if (root.page === "volume")
      return root.storageUrl;
    return root.homeUrl;
  }
  // The day the Billing page reads out: today until an arrow key or the
  // pointer picks another.
  property int selectedDay: -1
  // A running pod's usage graph, when there is any history to draw: each
  // share with a read, as [label key, its 24 slots, its value now, colour,
  // memory]. Every share is a line; compute and its memory share a colour,
  // GPU in the accent and CPU in the text colour, the memory line fainter.
  // A usage line's colour: its own, fainter for memory.
  function seriesColor(series) {
    return series[4] ? Util.mix(series[3], root.surface, 0.5) : series[3];
  }
  readonly property var podSeries: {
    var pod = root.pagePod;
    if (!pod || pod.status !== "running" || !pod.history)
      return [];
    var h = pod.history, u = pod.usage || {};
    var all = [["usage.gpu", h.gpu, u.gpu, root.accent, false], ["usage.vram", h.gpuMemory, u.gpuMemory, root.accent, true], ["usage.cpu", h.cpu, u.cpu, root.foreground, false], ["usage.ram", h.memory, u.memory, root.foreground, true]];
    return all.filter(function (m) {
      return m[1].some(function (v) {
        return v !== null;
      });
    });
  }

  // The keyboard cursor over the rows of the page in view. -1 until an arrow
  // key or the pointer picks one. On the overview the rows run pods,
  // serverless endpoints, volumes, then the GPUs.
  property int cursor: -1
  readonly property int volumeStart: root.pods.length + root.endpoints.length
  readonly property int gpuStart: root.volumeStart + root.volumes.length
  readonly property bool pageHasAction: root.allowActions && root.pagePod !== null && Runpod.podAction(root.pagePod) !== "" && root.pagePod.id !== root.actionId
  readonly property int rowCount: {
    if (root.page === "billing")
      return root.month ? root.month.pods.length : 0;
    if (root.page === "pod")
      return root.pageHasAction ? 1 : 0;
    if (root.page === "endpoint" || root.page === "volume")
      return 0;
    if (root.page === "deploy")
      return root.summary.board.length;
    return root.gpuStart + (root.showGpus ? root.summary.gpus.length : 0);
  }

  // Stop and start. A pod's action waits in pendingId until Enter (or its
  // button) confirms it; actionId is the pod whose action is under way, and
  // actionErrorId the one whose last action failed, with why.
  property string pendingId: ""
  property string pendingAction: ""
  property string actionId: ""
  property string actionVerb: ""
  property string actionError: ""
  property string actionErrorId: ""

  // The row item at a cursor index on the page in view, to scroll it into
  // view.
  function rowItem(index) {
    if (root.page === "billing")
      return billPodRepeater.itemAt(index);
    if (root.page === "pod")
      return podActionRow;
    if (root.page === "endpoint" || root.page === "volume")
      return null;
    if (root.page === "deploy")
      return boardRepeater.itemAt(index);
    if (index < root.pods.length)
      return podRepeater.itemAt(index);
    if (index < root.pods.length + root.endpoints.length)
      return endpointRepeater.itemAt(index - root.pods.length);
    if (index < root.volumeStart + root.volumes.length)
      return volumeRepeater.itemAt(index - root.volumeStart);
    return gpuRepeater.itemAt(index - root.gpuStart);
  }

  function money(value) {
    return strings.t("money").arg(Commons.I18n.formatNumber(value, 2));
  }

  function perHour(value) {
    return strings.t("perHour").arg(Commons.I18n.formatNumber(value, 2));
  }

  function perMonth(value) {
    return strings.t("perMonth").arg(Commons.I18n.formatNumber(value, 2));
  }

  function timeLabel(ms) {
    return new Date(ms).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat);
  }

  // A day of the charts ("Dec 9"), in the user's language. Noon UTC keeps
  // the date the same in every time zone that matters here; Runpod's days
  // are UTC days.
  function dayLabel(index) {
    if (!root.recent || index < 0 || index >= root.recent.days.length)
      return "";
    return new Date(root.recent.days[index].date + "T12:00:00Z").toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "MMM d");
  }

  function refresh() {
    if (!request.running)
      request.running = true;
  }

  function openUrl(url) {
    root.close();
    if (root.bar)
      root.bar.run("omarchy-launch-browser " + url);
  }

  function settle(text) {
    var envelope = text.length >= root.maxBytes ? {
      ok: false,
      code: "OVERSIZED"
    } : Runpod.parseEnvelope(text);
    if (envelope.ok) {
      root.account = envelope.data;
      root.errorCode = "";
      root.loadedAt = Date.now();
    } else {
      root.errorCode = envelope.code;
    }
    if (root.cursor >= root.rowCount)
      root.cursor = root.rowCount - 1;
    if (root.recent && root.selectedDay >= root.recent.today)
      root.selectedDay = -1;
  }

  // Into a page, remembering where we were; back comes out again.
  function openPage(name, id, cursorThere) {
    var trail = root.history.slice();
    trail.push({
      page: root.page,
      id: root.pageId,
      cursor: root.cursor
    });
    root.history = trail;
    root.cancelAction();
    root.page = name;
    root.pageId = id || "";
    root.cursor = cursorThere === undefined ? -1 : cursorThere;
    root.selectedDay = -1;
    flick.contentY = 0;
    Qt.callLater(root.scrollToCursor);
  }

  function back() {
    if (root.history.length === 0)
      return;
    var trail = root.history.slice();
    var last = trail.pop();
    root.history = trail;
    root.cancelAction();
    root.page = last.page;
    root.pageId = last.id;
    root.cursor = last.cursor;
    flick.contentY = 0;
    Qt.callLater(root.scrollToCursor);
  }

  function activate(index) {
    if (index < 0 || index >= root.rowCount)
      return;
    if (root.page === "billing") {
      var billed = root.month.pods[index];
      if (root.podById(billed.id))
        root.openPage("pod", billed.id);
      return;
    }
    if (root.page === "endpoint" || root.page === "volume")
      return;
    if (root.page === "pod") {
      if (root.pendingId !== "")
        root.runAction();
      else
        root.askAction(root.pagePod);
      return;
    }
    if (root.page === "deploy") {
      root.openUrl(root.deployUrl);
      return;
    }
    if (index < root.pods.length)
      root.openPage("pod", root.pods[index].id);
    else if (index < root.pods.length + root.endpoints.length)
      root.openPage("endpoint", root.endpoints[index - root.pods.length].id);
    else if (index < root.volumeStart + root.volumes.length)
      root.openPage("volume", root.volumes[index - root.volumeStart].id);
    else
      root.openPage("deploy", "", root.boardIndex(root.summary.gpus[index - root.gpuStart].name));
  }

  function findById(list, id) {
    for (var i = 0; i < list.length; i++)
      if (list[i].id === id)
        return list[i];
    return null;
  }

  // An endpoint's workers in one line: how many are up out of the most it
  // may run, and how many of those are busy. Without the workers read, its
  // limits alone.
  // short leaves the limits out when there are workers to count: the
  // endpoint's page header, where the page itself has the limits.
  function workersLine(e, short) {
    var limits = e.workersMin !== null && e.workersMax !== null ? strings.t("card.workers").arg(Commons.I18n.formatNumber(e.workersMin)).arg(Commons.I18n.formatNumber(e.workersMax)) : "";
    if (!e.workers || e.workers.total === 0)
      return limits;
    return [strings.t("workers.busy").arg(Commons.I18n.formatNumber(e.workers.busy)), strings.t("workers.up").arg(Commons.I18n.formatNumber(e.workers.total)), short ? "" : limits].filter(function (s) {
      return s !== "";
    }).join(" · ");
  }

  function volumeLine(v) {
    if (v.kind === "global")
      return strings.t("volume.global");
    return [v.size !== null ? strings.t("volume.size").arg(Commons.I18n.formatNumber(v.size)) : "", v.dataCenter, v.highPerformance ? strings.t("volume.fast") : ""].filter(function (s) {
      return s !== "";
    }).join(" · ");
  }

  function podById(id) {
    for (var i = 0; i < root.pods.length; i++)
      if (root.pods[i].id === id)
        return root.pods[i];
    return null;
  }

  function boardIndex(name) {
    for (var i = 0; i < root.summary.board.length; i++)
      if (root.summary.board[i].name === name)
        return i;
    return -1;
  }

  // Ask before stopping or starting a pod: the row says what will happen and
  // waits for Enter or its button.
  function askAction(pod) {
    var action = pod && root.allowActions && !actionRequest.running ? Runpod.podAction(pod) : "";
    if (action === "")
      return;
    root.actionError = "";
    root.actionErrorId = "";
    root.pendingId = pod.id;
    root.pendingAction = action;
  }

  function cancelAction() {
    root.pendingId = "";
    root.pendingAction = "";
  }

  function runAction() {
    if (root.pendingId === "" || actionRequest.running)
      return;
    root.actionId = root.pendingId;
    root.actionVerb = root.pendingAction;
    root.cancelAction();
    actionRequest.running = true;
  }

  function settleAction(text) {
    var envelope = Runpod.parseEnvelope(text);
    if (envelope.ok) {
      // Runpod takes a few seconds to move the pod; look now and again
      // shortly, then show what it says.
      root.refresh();
      followUp.restart();
      return;
    }
    root.actionError = envelope.code;
    root.actionErrorId = root.actionId;
    root.actionId = "";
  }

  // What a pod is: status, GPU and, while it runs, how long it has been up.
  function podSummary(pod) {
    return [strings.t("status." + pod.status), pod.gpu, pod.status === "running" && pod.uptime !== null ? root.uptimeText(pod.uptime) : ""].filter(function (s) {
      return s !== "";
    }).join(" · ");
  }

  // The detail line of a pod row: what it is, or the action in hand.
  function podMeta(pod) {
    if (pod.id === root.pendingId)
      return root.pendingAction === "start" && pod.costPerHr !== null ? strings.t("confirm.startAt").arg(root.perHour(pod.costPerHr)) : strings.t("confirm." + root.pendingAction);
    if (pod.id === root.actionId)
      return strings.t(root.actionVerb === "start" ? "action.starting" : "action.stopping");
    if (pod.id === root.actionErrorId && root.actionError !== "")
      return strings.t(Runpod.errorKey(root.actionError));
    // A pod with usage rings is plainly running; the line keeps its room for
    // what it runs on and how long.
    if (pod.usage !== null)
      return [pod.gpu, pod.uptime !== null ? root.uptimeText(pod.uptime) : ""].filter(function (s) {
        return s !== "";
      }).join(" · ");
    return root.podSummary(pod);
  }

  function podMetaColor(pod) {
    if (pod.status === "error" || (pod.id === root.actionErrorId && root.actionError !== ""))
      return root.urgent;
    return pod.id === root.pendingId ? root.foreground : root.dim;
  }

  function handleKey(event) {
    if (event.key === Qt.Key_Escape) {
      if (root.pendingId !== "")
        root.cancelAction();
      else if (root.page !== "")
        root.back();
      else
        root.close();
      return true;
    }
    if (event.key === Qt.Key_Backspace) {
      root.back();
      return true;
    }
    if (event.key === Qt.Key_S) {
      if (root.page === "pod")
        root.askAction(root.pagePod);
      else if (root.page === "" && root.cursor >= 0 && root.cursor < root.pods.length)
        root.askAction(root.pods[root.cursor]);
      return true;
    }
    // On the Billing page Left and Right walk the days of the chart.
    if (root.page === "billing" && root.recent && (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_H || event.key === Qt.Key_L)) {
      var step = (event.key === Qt.Key_Left || event.key === Qt.Key_H) ? -1 : 1;
      if (Commons.I18n.rightToLeft)
        step = -step;
      // No day picked yet: the first press picks today.
      root.selectedDay = root.selectedDay < 0 ? root.recent.today - 1 : Math.max(0, Math.min(root.recent.today - 1, root.selectedDay + step));
      return true;
    }
    if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
      // Past the last row the page scrolls on to its end, so what sits
      // below the rows (the last of a long page) is in reach too.
      if (root.rowCount > 0 && root.cursor < root.rowCount - 1)
        root.cursor = root.cursor + 1;
      else
        flick.contentY = Math.max(0, flick.contentHeight - flick.height);
      return true;
    }
    if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
      if (root.rowCount > 0)
        root.cursor = Math.max(0, root.cursor - 1);
      return true;
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      if (root.pendingId !== "")
        root.runAction();
      else
        root.activate(root.cursor);
      return true;
    }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      root.switchPanel(event.key === Qt.Key_Backtab ? -1 : 1);
      return true;
    }
    if (event.key === Qt.Key_R) {
      root.refresh();
      return true;
    }
    if (event.key === Qt.Key_B) {
      if (root.page === "")
        root.openPage("billing");
      return true;
    }
    if (event.key === Qt.Key_O) {
      root.openUrl(root.pageUrl);
      return true;
    }
    return false;
  }

  readonly property var barValue: root.loaded ? Runpod.barText(root.barMode, root.summary) : null
  readonly property string barLabel: root.barValue === null ? "" : root.barValue.kind === "money" ? root.money(root.barValue.value) : root.perHour(root.barValue.value)
  // What the bar shows. It holds still while the panel is open: a label that
  // changes width moves the panel's anchor, and the panel closes when it does.
  property string shownLabel: ""
  onBarLabelChanged: if (!root.opened)
    root.shownLabel = root.barLabel

  readonly property string tooltip: {
    if (root.errorCode !== "")
      return strings.t("tooltip.error").arg(strings.t(Runpod.errorKey(root.errorCode)));
    if (!root.loaded || root.summary.balance === null)
      return strings.t("tooltip.loading");
    if (root.summary.failedPods > 0)
      return strings.tn("tooltip.failed", root.summary.failedPods).arg(Commons.I18n.formatNumber(root.summary.failedPods));
    if (root.summary.lowBalance)
      return strings.t("tooltip.low").arg(Commons.I18n.formatNumber(root.summary.balance, 2)).arg(Commons.I18n.formatNumber(root.lowBalance));
    if (root.summary.runningPods > 0)
      return strings.tn("tooltip.running", root.summary.runningPods).arg(Commons.I18n.formatNumber(root.summary.runningPods)).arg(Commons.I18n.formatNumber(root.summary.spendPerHr || 0, 2));
    return strings.t("tooltip.idle").arg(Commons.I18n.formatNumber(root.summary.balance, 2));
  }

  readonly property string overviewMeta: {
    // The box under the rule says what went wrong; the header stays short.
    if (root.errorCode !== "" && !root.loaded)
      return strings.t("hero.error");
    if (!root.loaded)
      return strings.t("hero.loading");
    // A refresh failed after an earlier one worked: keep the numbers, but say
    // they are old and why.
    if (root.errorCode !== "")
      return strings.t("hero.stale").arg(root.timeLabel(root.loadedAt));
    // The balance and how long it lasts at the running pods' rate (their
    // dots say which run); with nothing running, when it was read.
    var parts = [];
    if (root.summary.balance !== null)
      parts.push(strings.t("hero.balance").arg(root.money(root.summary.balance)));
    if (root.summary.runningPods > 0 && root.summary.hoursLeft !== null)
      parts.push(strings.t("hero.lasts").arg(root.lastingText(root.summary.hoursLeft)));
    if (root.summary.runningPods === 0)
      parts.push(strings.t("hero.updated").arg(root.timeLabel(root.loadedAt)));
    return parts.join(" · ");
  }

  readonly property string heroTitle: {
    if (root.page === "billing")
      return strings.t("page.billing");
    if (root.page === "deploy")
      return strings.t("page.deploy");
    if (root.page === "pod")
      return root.pagePod ? root.pagePod.name : root.pageId;
    if (root.page === "endpoint")
      return root.pageEndpoint ? root.pageEndpoint.name : root.pageId;
    if (root.page === "volume")
      return root.pageVolume ? root.pageVolume.name : root.pageId;
    return strings.t("hero.title");
  }
  readonly property string heroMeta: {
    // The Billing page keeps the overview's line: it is the account's.
    if (root.page === "billing")
      return root.overviewMeta;
    if (root.page === "deploy")
      return strings.t("page.deployMeta");
    // A pod's page: its GPU, then what it costs and, while it runs, for
    // how long (being up says it runs); otherwise its state first.
    if (root.page === "pod") {
      var pod = root.pagePod;
      if (!pod)
        return "";
      var upFor = pod.status === "running" && pod.uptime !== null;
      var cost = (pod.status === "running" || pod.status === "starting") && pod.costPerHr !== null ? root.perHour(pod.costPerHr) : pod.storageMonthly !== null ? root.perMonth(pod.storageMonthly) : "";
      return [upFor ? "" : strings.t("status." + pod.status), pod.gpu, cost, upFor ? root.uptimeText(pod.uptime, false) : ""].filter(function (s) {
        return s !== "";
      }).join(" · ");
    }
    if (root.page === "endpoint")
      return root.pageEndpoint ? [strings.t("page.serverless"), root.workersLine(root.pageEndpoint, true)].filter(function (s) {
        return s !== "";
      }).join(" · ") : "";
    if (root.page === "volume")
      return root.pageVolume ? root.volumeLine(root.pageVolume) : "";
    return root.overviewMeta;
  }

  // What this month's spend went to: amounts per kind, in the console's
  // order, and whether more than one kind cost something (only then is a
  // split worth drawing).
  readonly property var kindAmounts: root.loaded ? [root.summary.monthPods || 0, root.summary.monthServerless || 0, root.summary.monthStorage || 0] : [0, 0, 0]
  readonly property bool showSplit: root.kindAmounts.filter(function (v) {
    return v > 0.005;
  }).length > 1
  // Whether the last 30 days went to more than one kind: the Billing chart's
  // by-kind line shows for the whole window then, or not at all.
  readonly property bool recentSplit: {
    if (!root.recent)
      return false;
    var sums = [0, 0, 0];
    for (var i = 0; i < root.recent.days.length; i++) {
      sums[0] += root.recent.days[i].pods;
      sums[1] += root.recent.days[i].serverless;
      sums[2] += root.recent.days[i].storage;
    }
    return sums.filter(function (v) {
      return v > 0.005;
    }).length > 1;
  }
  // Billing's BY POD list, which carries the month's total when there is no
  // split to show.
  readonly property bool billByPod: root.month !== null && root.month.pods.length > 0

  // How long a pod has been up: minutes, then hours, then days. "up 41
  // min" in a row's detail line; bare ("41 min") under an UPTIME label.
  function uptimeText(seconds, bare) {
    var prefix = bare ? "duration." : "uptime.";
    if (seconds >= 172800)
      return strings.tn(prefix + "days", Math.floor(seconds / 86400)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 86400)));
    if (seconds >= 3600)
      return strings.tn(prefix + "hours", Math.floor(seconds / 3600)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 3600)));
    if (seconds < 60)
      return strings.t(prefix + "justStarted");
    return strings.tn(prefix + "minutes", Math.floor(seconds / 60)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 60)));
  }

  function lastingText(hours) {
    if (hours >= 48)
      return strings.tn("card.days", Math.floor(hours / 24)).arg(Commons.I18n.formatNumber(Math.floor(hours / 24)));
    var whole = Math.floor(hours);
    return strings.tn("card.hours", whole).arg(Commons.I18n.formatNumber(whole));
  }

  function levelColor(level) {
    return level === "urgent" ? root.urgent : level === "warning" ? root.warning : root.foreground;
  }

  function statusColor(status) {
    // Filled and bright while it runs, red when it failed, hollow and dim
    // otherwise. Themes have no green to lean on, and their accent can sit
    // close to the urgent colour.
    if (status === "running" || status === "starting")
      return root.foreground;
    if (status === "error")
      return root.urgent;
    return root.dim;
  }

  // A pod's line on the Billing page: its name while it still exists.
  function billedName(id) {
    var pod = root.podById(id);
    return pod ? pod.name : strings.t("card.removedPod").arg(id);
  }

  // Keep the keyboard cursor's row in view, scrolling the panel as the
  // built-in Dropbox panel does.
  function scrollToCursor() {
    if (root.cursor < 0)
      return;
    var item = root.rowItem(root.cursor);
    if (!item)
      return;
    var margin = Style.space(6);
    var top = item.mapToItem(flick.contentItem, 0, 0).y;
    var bottom = top + item.height;
    var maxY = Math.max(0, flick.contentHeight - flick.height);
    if (top < flick.contentY + margin)
      flick.contentY = Math.max(0, top - margin);
    else if (bottom > flick.contentY + flick.height - margin)
      flick.contentY = Math.min(maxY, bottom + margin - flick.height);
  }

  onCursorChanged: {
    // Moving to another row drops a question that was not answered.
    if (root.pendingId !== "" && root.page === "" && !(root.cursor >= 0 && root.cursor < root.pods.length && root.pods[root.cursor].id === root.pendingId))
      root.cancelAction();
    root.scrollToCursor();
  }

  // A page to open on, for `omarchy-shell yamz8.runpod billing`.
  property string startPage: ""

  onOpenedChanged: {
    root.cursor = -1;
    root.page = "";
    root.pageId = "";
    root.history = [];
    root.cancelAction();
    root.actionError = "";
    root.actionErrorId = "";
    flick.contentY = 0;
    if (!root.opened)
      root.shownLabel = root.barLabel;
    if (root.opened) {
      root.refresh();
      if (root.startPage !== "")
        root.openPage(root.startPage);
    }
    root.startPage = "";
  }
  Component.onCompleted: root.refresh()

  // The panel answers its own IPC target, to add a way straight in to the
  // Billing page:
  //   omarchy-shell yamz8.runpod billing
  manageIpc: false

  IpcHandler {
    target: root.ipcTarget

    function open(): void {
      root.open();
    }
    function close(): void {
      root.close();
    }
    function show(): void {
      root.open();
    }
    function hide(): void {
      root.close();
    }
    function toggle(): void {
      root.toggle();
    }
    function billing(): void {
      if (root.opened) {
        if (root.page !== "billing")
          root.openPage("billing");
        return;
      }
      root.startPage = "billing";
      root.open();
    }
  }

  Translations {
    id: strings

    directory: Qt.resolvedUrl("i18n")
  }

  // Background refresh, every refreshMinutes; 0 turns it off, and the panel
  // still refreshes whenever it opens.
  Timer {
    interval: Math.max(1, root.refreshMinutes) * 60000
    running: root.refreshMinutes > 0
    repeat: true
    onTriggered: root.refresh()
  }

  // A second look a few seconds after a stop or start, when Runpod has
  // usually moved the pod; the row then shows its state again.
  Timer {
    id: followUp

    interval: 6000
    onTriggered: {
      root.actionId = "";
      root.refresh();
    }
  }

  Process {
    id: actionRequest

    command: [root.helperPath, root.actionVerb, root.actionId]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.settleAction(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
  }

  Process {
    id: request

    command: [root.helperPath, "summary"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.settle(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
  }

  // The bar underlines a widget while its panel is open. It marks the
  // Runpod icon alone, as it does the icons beside it, not the money too.
  property Item barMark: null
  readonly property Item openPanelIndicatorItem: root.barMark

  BarIconButton {
    id: barButton

    anchors.fill: parent
    bar: root.bar
    labelText: root.shownLabel
    active: root.loaded && root.summary.alert
    tooltipText: root.tooltip
    // Runpod's mark at the bar's icon size, as GoDaddy draws its own.
    iconComponent: Component {
      Item {
        Component.onCompleted: root.barMark = this

        RunpodMark {
          anchors.centerIn: parent
          size: Style.bar.iconCanvas
          color: barButton.active ? root.urgent : root.barForeground
        }
      }
    }
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.RightButton)
        root.refresh();
      else
        root.toggle();
    }
  }

  KeyboardPanel {
    id: popout

    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: pageKeys
    contentWidth: popout.fittedContentWidth(Style.space(380))
    // Lists stop at a comfortable height and scroll. The Billing page may
    // use the screen's full height, so it shows whole.
    contentHeight: popout.fittedContentHeight(content.implicitHeight, root.page === "billing" ? 0 : Style.space(680))

    Item {
      id: pageKeys

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function (event) {
        if (root.handleKey(event))
          event.accepted = true;
      }
    }

    // The scrolling area reaches into the panel's padding by the gutter, so
    // rows can, while the text inside keeps the panel's own edge.
    Flickable {
      id: flick

      anchors.fill: parent
      anchors.leftMargin: -root.gutter
      anchors.rightMargin: -root.gutter
      contentWidth: width
      contentHeight: content.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      interactive: contentHeight > height
      ScrollBar.vertical: ScrollBar {
        policy: ScrollBar.AsNeeded
      }

      Column {
        id: content

        x: root.gutter
        width: flick.width - 2 * root.gutter
        spacing: Style.space(12)

        // ── Header ───────────────────────────────────────────────────────
        // The overview carries Runpod's mark; a page carries a back arrow in
        // its place, and its own title.
        PanelHero {
          width: parent.width
          title: root.heroTitle
          meta: root.heroMeta
          foreground: root.foreground
          fontFamily: root.fontFamily
          // Every page, Billing included, goes back with an arrow in the
          // mark's place, and offers the console in the corner.
          iconComponent: root.page === "" ? markIcon : backIcon

          trailingControl: Component {
            Row {
              spacing: Style.space(6)

              HeroButton {
                visible: root.page !== ""
                glyph: root.glyphOpen
                tooltip: strings.t("button.console")
                fontFamily: root.fontFamily
                onClicked: root.openUrl(root.pageUrl)
              }

              HeroButton {
                visible: root.page === ""
                glyph: root.glyphBilling
                tooltip: strings.t("button.billing")
                fontFamily: root.fontFamily
                onClicked: root.openPage("billing")
              }
            }
          }
        }

        RunpodRule {
          foreground: root.foreground
        }

        // ── Can't read the account ───────────────────────────────────────
        CursorSurface {
          width: parent.width
          visible: root.errorCode !== ""
          bordered: true
          foreground: root.foreground
          implicitHeight: errorRow.implicitHeight + Style.space(28)

          RowLayout {
            id: errorRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.space(14)
            spacing: Style.space(10)

            Text {
              Layout.alignment: Qt.AlignTop
              textFormat: Text.PlainText
              text: root.glyphWarning
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.icon
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              text: strings.t(Runpod.errorKey(root.errorCode))
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }
          }
        }

        // ════ Overview ═══════════════════════════════════════════════════
        Column {
          id: overview

          width: parent.width
          visible: root.page === ""
          spacing: root.sectionGap

          // The last 30 days' spend, as on every page: the total in the
          // corner, or the day under the pointer. Opens Billing, which has
          // the same chart with each day's split.
          Section {
            visible: root.loaded || root.errorCode === ""
            title: strings.t("card.last30")
            value: !root.recent ? "" : overviewBars.hovered >= 0 ? strings.t("card.dayValue").arg(root.dayLabel(overviewBars.hovered)).arg(root.money(root.recent.days[overviewBars.hovered].total)) : root.money(root.recent.total)

            DayBars {
              id: overviewBars

              width: parent.width
              height: root.chartHeight
              days: root.recent ? root.recent.days : []
              max: root.recent ? root.recent.max : 0
              todayIndex: root.recent ? root.recent.today - 1 : -1

              TapHandler {
                enabled: root.loaded
                cursorShape: Qt.PointingHandCursor
                onTapped: root.openPage("billing")
              }
            }
          }

          RunpodRule {
            visible: root.loaded
            foreground: root.foreground
          }

          EmptyLine {
            visible: root.showNothing
            text: strings.t("card.nothing")
          }

          // ── Pods ───────────────────────────────────────────────────────
          Section {
            visible: root.showPods
            title: root.pods.length > 0 ? strings.t("card.podsCount").arg(Commons.I18n.formatNumber(root.pods.length)) : strings.t("card.pods")
            heads: root.pods.some(function (pod) {
              return pod.usage !== null;
            }) ? [strings.t("usage.load"), strings.t("usage.mem")] : []

            EmptyLine {
              visible: root.podsFailed
              text: strings.t("card.listFailed")
            }

            Repeater {
              id: podRepeater

              model: root.pods

              Row_ {
                required property var modelData
                required property int index

                rowIndex: index
                glyphText: modelData.status === "stopped" || modelData.status === "unknown" ? root.glyphDotOff : root.glyphDot
                glyphColor: root.statusColor(modelData.status)
                title: modelData.name
                meta: root.podMeta(modelData)
                metaColor: root.podMetaColor(modelData)
                usage: modelData.usage
                trailing: (modelData.status === "running" || modelData.status === "starting") && modelData.costPerHr !== null ? root.perHour(modelData.costPerHr) : modelData.storageMonthly !== null ? root.perMonth(modelData.storageMonthly) : ""
                trailingColor: modelData.status === "stopped" ? root.dim : root.foreground
                actionKind: root.allowActions && modelData.id !== root.actionId ? Runpod.podAction(modelData) : ""
                confirming: modelData.id === root.pendingId
                onActionClicked: {
                  if (root.pendingId === modelData.id)
                    root.runAction();
                  else
                    root.askAction(modelData);
                }
              }
            }
          }

          // ── Serverless ─────────────────────────────────────────────────
          Section {
            visible: root.showEndpoints
            title: root.endpoints.length > 0 ? strings.t("card.endpointsCount").arg(Commons.I18n.formatNumber(root.endpoints.length)) : strings.t("card.endpoints")

            EmptyLine {
              visible: root.endpointsFailed
              text: strings.t("card.listFailed")
            }

            Repeater {
              id: endpointRepeater

              model: root.endpoints

              Row_ {
                required property var modelData
                required property int index

                rowIndex: root.pods.length + index
                glyphText: root.glyphEndpoint
                title: modelData.name
                meta: root.workersLine(modelData)
              }
            }
          }

          // ── Storage ────────────────────────────────────────────────────
          // Network volumes, which cost money whether or not anything uses
          // them; each opens the console's Storage page.
          Section {
            visible: root.showVolumes
            title: root.volumes.length > 0 ? strings.t("card.storageCount").arg(Commons.I18n.formatNumber(root.volumes.length)) : strings.t("card.storage")

            EmptyLine {
              visible: root.volumesFailed
              text: strings.t("card.listFailed")
            }

            Repeater {
              id: volumeRepeater

              model: root.volumes

              Row_ {
                required property var modelData
                required property int index

                rowIndex: root.volumeStart + index
                glyphText: root.glyphVolume
                title: modelData.name
                meta: root.volumeLine(modelData)
                trailing: modelData.monthly !== null ? root.perMonth(modelData.monthly) : ""
              }
            }
          }

          // ── Deploy ─────────────────────────────────────────────────────
          // While nothing runs: the common GPUs as the console's Deploy page
          // shows them, one line each. Each opens the Deploy page, at that
          // GPU, with every other one.
          RunpodRule {
            visible: root.showGpus && (root.showPods || root.showEndpoints || root.showVolumes)
            foreground: root.foreground
          }

          Section {
            visible: root.showGpus
            title: strings.t("card.deploy")
            // The page behind these rows has the rest.
            value: root.summary.board.length > root.summary.gpus.length ? strings.t("card.moreGpus").arg(Commons.I18n.formatNumber(root.summary.board.length - root.summary.gpus.length)) : ""

            Repeater {
              id: gpuRepeater

              model: root.showGpus ? root.summary.gpus : []

              GpuLine {
                required property var modelData
                required property int index

                rowIndex: root.gpuStart + index
                gpu: modelData
              }
            }
          }
        }

        // ════ Billing page ═══════════════════════════════════════════════
        Column {
          width: parent.width
          visible: root.page === "billing"
          spacing: root.sectionGap

          // The same chart block as every page's: the 30 days' total in the
          // corner, or the day in hand (under the pointer, else the one the
          // arrow keys or a click picked) and what it cost.
          Section {
            visible: root.recent !== null
            title: strings.t("card.last30")
            value: {
              if (!root.recent)
                return "";
              var shown = bigBars.hovered >= 0 ? bigBars.hovered : root.selectedDay;
              return shown >= 0 ? strings.t("card.dayValue").arg(root.dayLabel(shown)).arg(root.money(root.recent.days[shown].total)) : root.money(root.recent.total);
            }

            DayBars {
              id: bigBars

              width: parent.width
              height: root.chartHeight
              stacked: true
              days: root.recent ? root.recent.days : []
              max: root.recent ? root.recent.max : 0
              todayIndex: root.recent ? root.recent.today - 1 : -1
              selected: root.selectedDay
              onPicked: function (index) {
                root.selectedDay = index;
              }
            }

            // What the day in hand went to, by kind, when the 30 days went to
            // more than one kind. Decided for the whole window, so walking
            // the days never changes the page's height.
            Caption {
              width: parent.width
              elide: Text.ElideRight
              visible: root.recentSplit
              readonly property int shown: bigBars.hovered >= 0 ? bigBars.hovered : root.selectedDay
              // The day in hand, or the 30 days summed while none is.
              readonly property var day: {
                if (!root.recent)
                  return null;
                if (shown >= 0)
                  return root.recent.days[shown];
                var sum = { pods: 0, serverless: 0, storage: 0 };
                for (var i = 0; i < root.recent.days.length; i++) {
                  sum.pods += root.recent.days[i].pods;
                  sum.serverless += root.recent.days[i].serverless;
                  sum.storage += root.recent.days[i].storage;
                }
                return sum;
              }
              text: {
                if (!day)
                  return "";
                var parts = [], values = [day.pods, day.serverless, day.storage];
                for (var i = 0; i < 3; i++)
                  if (values[i] > 0.005)
                    parts.push(strings.t(root.kindKeys[i]).arg(root.money(values[i])));
                return parts.length > 0 ? parts.join(" · ") : strings.t("money").arg(Commons.I18n.formatNumber(0, 2));
              }
            }
          }

          // This month's total and what it went to, when more than one kind
          // cost something (a single kind's bar would only repeat the total,
          // which BY POD carries then), or when there is no BY POD to carry it.
          Section {
            visible: root.showSpent && (root.showSplit || !root.billByPod)
            title: strings.t("card.thisMonth")
            value: root.showSpent ? root.money(root.summary.spentMonth) : ""

            SplitBar {
              visible: root.showSplit
              width: parent.width
              amounts: root.kindAmounts
            }

            KindLegend {
              visible: root.showSplit
              width: parent.width
              amounts: root.kindAmounts
              showAll: true
            }
          }

          // What each pod cost this month, most first, as bars against the
          // most expensive one. A pod still on the account opens its page.
          Section {
            visible: root.billByPod
            title: strings.t("card.byPod")
            value: root.showSpent && !root.showSplit ? strings.t("card.monthTotal").arg(root.money(root.summary.spentMonth)) : ""

            Repeater {
              id: billPodRepeater

              model: root.page === "billing" && root.month ? root.month.pods : []

              BarRow {
                required property var modelData
                required property int index

                rowIndex: index
                title: root.billedName(modelData.id)
                titleColor: root.podById(modelData.id) ? root.foreground : root.dim
                value: root.money(modelData.total)
                fraction: root.month.pods.length > 0 && root.month.pods[0].total > 0 ? modelData.total / root.month.pods[0].total : 0
              }
            }
          }

          EmptyLine {
            visible: root.showSpent && root.summary.spentMonth <= 0.005
            text: strings.t("card.noSpend")
          }
        }

        // ════ Pod page ═══════════════════════════════════════════════════
        Column {
          width: parent.width
          visible: root.page === "pod"
          spacing: root.sectionGap

          EmptyLine {
            visible: root.pagePod === null
            text: strings.t("page.podGone")
          }

          // A running pod: how busy it has been, the last two hours, every
          // share in one graph, named with its value above it.
          UsageLines {
            width: parent.width
            visible: root.podSeries.length > 0
            series: root.podSeries
          }

          Section {
            visible: root.pagePod !== null && root.recent !== null && root.podSeries.length === 0
            title: strings.t("card.last30")
            // The 30 days' total, or the day under the pointer.
            value: !root.pagePodRecent ? "" : podBars.hovered >= 0 ? strings.t("card.dayValue").arg(root.dayLabel(podBars.hovered)).arg(root.money(root.pagePodRecent.days[podBars.hovered])) : root.money(root.pagePodRecent.total)

            DayBars {
              id: podBars

              width: parent.width
              height: root.chartHeight
              days: root.recent ? root.recent.days : []
              series: root.pagePodRecent ? root.pagePodRecent.days : null
              max: {
                var top = 0;
                if (root.pagePodRecent)
                  for (var i = 0; i < root.pagePodRecent.days.length; i++)
                    top = Math.max(top, root.pagePodRecent.days[i]);
                return top;
              }
              todayIndex: root.recent ? root.recent.today - 1 : -1
            }
          }

          // A few quiet lines under the graph, no heading: what it has.
          Column {
            readonly property var pod: root.pagePod

            width: parent.width
            visible: pod !== null
            spacing: Style.space(4)

            InfoPair {
              readonly property var pod: parent.pod
              visible: pod !== null && pod.vcpus !== null && pod.memory !== null
              label: strings.t("detail.compute")
              value: visible ? strings.t("detail.computeValue").arg(Commons.I18n.formatNumber(pod.vcpus)).arg(Commons.I18n.formatNumber(pod.memory)) : ""
            }

            InfoPair {
              readonly property var pod: parent.pod
              visible: pod !== null && (pod.containerDisk !== null || pod.volumeDisk !== null)
              label: strings.t("detail.disk")
              value: {
                if (!visible)
                  return "";
                var parts = [];
                if (pod.containerDisk !== null)
                  parts.push(strings.t("detail.container").arg(Commons.I18n.formatNumber(pod.containerDisk)));
                if (pod.volumeDisk !== null)
                  parts.push(strings.t("detail.volume").arg(Commons.I18n.formatNumber(pod.volumeDisk)));
                return parts.join(" · ");
              }
            }
          }
        }

        // ════ Endpoint page ══════════════════════════════════════════════
        // One serverless endpoint: its workers now, this month's spend, and
        // how it scales. Never its container settings: those carry the
        // endpoint's environment variables, which the plugin does not read.
        Column {
          width: parent.width
          visible: root.page === "endpoint"
          spacing: root.sectionGap

          EmptyLine {
            visible: root.pageEndpoint === null
            text: strings.t("page.endpointGone")
          }

          ItemMonth {
            visible: root.pageEndpoint !== null && root.recent !== null
          }

          Row {
            width: parent.width
            visible: root.pageEndpoint !== null

            Stat {
              width: parent.width / 3
              label: strings.t("stat.workers")
              value: !root.pageEndpoint ? "—" : root.pageEndpoint.workers ? strings.t("stat.workersValue").arg(Commons.I18n.formatNumber(root.pageEndpoint.workers.total)).arg(root.pageEndpoint.workersMax !== null ? Commons.I18n.formatNumber(root.pageEndpoint.workersMax) : "—") : root.pageEndpoint.workersMax !== null ? strings.t("stat.workersMax").arg(Commons.I18n.formatNumber(root.pageEndpoint.workersMax)) : "—"
              valueColor: root.pageEndpoint && root.pageEndpoint.workers && root.pageEndpoint.workers.total > 0 ? root.foreground : root.dim
            }

            Stat {
              width: parent.width / 3
              label: strings.t("stat.today")
              readonly property real today: root.pageItemMonth && root.month ? root.pageItemMonth.days[root.month.today - 1] : 0
              value: root.money(today)
              valueColor: today > 0 ? root.foreground : root.dim
            }

            Stat {
              width: parent.width / 3
              label: strings.t("stat.month")
              value: root.money(root.pageItemMonth ? root.pageItemMonth.total : 0)
              valueColor: root.pageItemMonth ? root.foreground : root.dim
            }
          }

          // Each worker that is up, as the console's Workers tab lists them.
          Section {
            visible: root.pageEndpoint !== null
            title: strings.t("card.workersNow")

            EmptyLine {
              visible: root.pageEndpoint !== null && (!root.pageEndpoint.workers || root.pageEndpoint.workers.total === 0)
              text: root.pageEndpoint && !root.pageEndpoint.workers ? strings.t("card.workersUnread") : strings.t("card.noWorkers")
            }

            Column {
              width: parent.width
              spacing: Style.space(4)

              Repeater {
                model: root.pageEndpoint && root.pageEndpoint.workers ? root.pageEndpoint.workers.list : []

                InfoPair {
                  required property var modelData
                  label: strings.t("worker." + modelData.state)
                  value: [modelData.gpu, modelData.uptime !== null ? root.uptimeText(modelData.uptime, true) : ""].filter(function (s) {
                    return s !== "";
                  }).join(" · ")
                }
              }
            }
          }

          Section {
            visible: root.pageEndpoint !== null
            title: strings.t("card.details")

            Column {
              width: parent.width
              spacing: Style.space(4)

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.gpus")
                value: !root.pageEndpoint ? "" : root.pageEndpoint.cpu ? strings.t("detail.cpu") : root.pageEndpoint.gpus.join(", ")
              }

              InfoPair {
                visible: root.pageEndpoint !== null && root.pageEndpoint.gpuCount !== null && root.pageEndpoint.gpuCount > 0 && !root.pageEndpoint.cpu
                label: strings.t("detail.gpuCount")
                value: root.pageEndpoint && root.pageEndpoint.gpuCount !== null ? Commons.I18n.formatNumber(root.pageEndpoint.gpuCount) : ""
              }

              InfoPair {
                visible: root.pageEndpoint !== null && root.pageEndpoint.workersMin !== null && root.pageEndpoint.workersMax !== null
                label: strings.t("detail.workers")
                value: root.pageEndpoint && root.pageEndpoint.workersMin !== null && root.pageEndpoint.workersMax !== null ? strings.t("detail.workersValue").arg(Commons.I18n.formatNumber(root.pageEndpoint.workersMin)).arg(Commons.I18n.formatNumber(root.pageEndpoint.workersMax)) : ""
              }

              InfoPair {
                visible: root.pageEndpoint !== null && root.pageEndpoint.idleTimeout !== null
                label: strings.t("detail.idle")
                value: root.pageEndpoint && root.pageEndpoint.idleTimeout !== null ? strings.t("detail.seconds").arg(Commons.I18n.formatNumber(root.pageEndpoint.idleTimeout)) : ""
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.scaling")
                value: {
                  var e = root.pageEndpoint;
                  if (!e || e.scaler === "")
                    return "";
                  var n = e.scalerValue !== null ? Commons.I18n.formatNumber(e.scalerValue) : "—";
                  return e.scaler === "QUEUE_DELAY" ? strings.t("scaling.queue").arg(n) : strings.t("scaling.requests").arg(n);
                }
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.locations")
                value: root.pageEndpoint ? root.pageEndpoint.locations : ""
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.endpointId")
                value: root.pageEndpoint ? root.pageEndpoint.id : ""
              }
            }
          }
        }

        // ════ Volume page ════════════════════════════════════════════════
        // One network or global volume: what it holds and costs.
        Column {
          width: parent.width
          visible: root.page === "volume"
          spacing: root.sectionGap

          EmptyLine {
            visible: root.pageVolume === null
            text: strings.t("page.volumeGone")
          }

          // runpodctl bills network volumes; a global volume's usage is not
          // in it yet, so its page has no month to show.
          ItemMonth {
            visible: root.pageVolume !== null && root.pageVolume.kind === "network" && root.recent !== null
          }

          Row {
            width: parent.width
            visible: root.pageVolume !== null

            // A global volume has no size to show: when it was made instead.
            readonly property bool global: root.pageVolume !== null && root.pageVolume.kind === "global"

            Stat {
              width: parent.width / 3
              label: parent.global ? strings.t("stat.created") : strings.t("stat.size")
              value: !root.pageVolume ? "—" : parent.global ? (root.pageVolume.created || "—") : root.pageVolume.size !== null ? strings.t("volume.size").arg(Commons.I18n.formatNumber(root.pageVolume.size)) : "—"
              valueColor: root.pageVolume && (parent.global || root.pageVolume.size !== null) ? root.foreground : root.dim
            }

            Stat {
              width: parent.width / 3
              label: strings.t("stat.price")
              value: !root.pageVolume ? "—" : root.pageVolume.monthly !== null ? root.perMonth(root.pageVolume.monthly) : strings.t("stat.byUse")
              valueColor: root.pageVolume && root.pageVolume.monthly !== null ? root.foreground : root.dim
            }

            // runpodctl has no billing for global volumes: a dash, not $0.
            Stat {
              width: parent.width / 3
              label: strings.t("stat.month")
              value: parent.global ? "—" : root.money(root.pageItemMonth ? root.pageItemMonth.total : 0)
              valueColor: root.pageItemMonth ? root.foreground : root.dim
            }
          }

          Section {
            visible: root.pageVolume !== null
            title: strings.t("card.details")

            Column {
              width: parent.width
              spacing: Style.space(4)

              InfoPair {
                visible: root.pageVolume !== null
                label: strings.t("detail.type")
                value: !root.pageVolume ? "" : root.pageVolume.kind === "global" ? strings.t("volume.global") : root.pageVolume.highPerformance ? strings.t("volume.fast") : strings.t("volume.standard")
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.dataCenter")
                value: root.pageVolume ? root.pageVolume.dataCenter : ""
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.volumeId")
                value: root.pageVolume ? root.pageVolume.id : ""
              }
            }
          }
        }

        // ════ Deploy page ════════════════════════════════════════════════
        // Every GPU Runpod lists, in stock first and cheapest first, with
        // Secure and Community Cloud side by side.
        Column {
          width: parent.width
          visible: root.page === "deploy"
          spacing: Style.space(6)

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              Layout.fillWidth: true
              text: strings.t("card.gpusCount").arg(Commons.I18n.formatNumber(root.summary.board.length)).toLocaleUpperCase()
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            PanelSectionHeader {
              Layout.preferredWidth: root.priceColumn
              horizontalAlignment: Text.AlignRight
              text: strings.t("card.secure")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            PanelSectionHeader {
              Layout.preferredWidth: root.priceColumn
              horizontalAlignment: Text.AlignRight
              text: strings.t("card.community")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }
          }

          Repeater {
            id: boardRepeater

            model: root.page === "deploy" ? root.summary.board : []

            GpuLine {
              required property var modelData
              required property int index

              rowIndex: index
              gpu: modelData
              board: true
            }
          }
        }
      }
    }
  }

  readonly property real priceColumn: Style.space(76)

  Component {
    id: markIcon

    Item {
      implicitWidth: Style.font.display
      implicitHeight: Style.font.display

      RunpodMark {
        anchors.centerIn: parent
        size: Math.round(Style.font.display * 0.9)
        color: root.foreground
      }
    }
  }

  // Back to where the page was opened from, as Esc and Backspace go.
  Component {
    id: backIcon

    Rectangle {
      implicitWidth: Style.font.display
      implicitHeight: Style.font.display
      radius: Style.space(6)
      color: backArea.containsMouse ? Util.alpha(root.foreground, 0.1) : "transparent"

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.glyphBack
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.icon
      }

      MouseArea {
        id: backArea

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.back()
      }
    }
  }

  // A section: its header, with an optional value at the far end, over its
  // rows. Rows reach into the gutter on their own.
  // The last 30 days of the endpoint or volume in view, a bar a day, as the
  // pod page draws a pod's.
  component ItemMonth: Section {
    title: strings.t("card.last30")
    value: !root.pageItemRecent ? "" : itemBars.hovered >= 0 ? strings.t("card.dayValue").arg(root.dayLabel(itemBars.hovered)).arg(root.money(root.pageItemRecent.days[itemBars.hovered])) : root.money(root.pageItemRecent.total)

    DayBars {
      id: itemBars

      width: parent.width
      height: root.chartHeight
      days: root.recent ? root.recent.days : []
      series: root.pageItemRecent ? root.pageItemRecent.days : null
      max: {
        var top = 0;
        if (root.pageItemRecent)
          for (var i = 0; i < root.pageItemRecent.days.length; i++)
            top = Math.max(top, root.pageItemRecent.days[i]);
        return top;
      }
      todayIndex: root.recent ? root.recent.today - 1 : -1
    }
  }

  component Section: Column {
    id: section

    property string title: ""
    property string value: ""
    // Heads over the gauges at the end of the rows, one per gauge.
    property var heads: []

    width: parent ? parent.width : 0
    spacing: Style.space(6)

    RowLayout {
      width: section.width
      spacing: Style.space(8)

      PanelSectionHeader {
        Layout.fillWidth: true
        text: section.title
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      Caption {
        visible: section.value !== ""
        text: section.value
      }

      Row {
        visible: section.heads.length > 0
        spacing: root.gaugeGap

        Repeater {
          model: section.heads

          PanelSectionHeader {
            required property var modelData

            width: root.gaugeSize
            horizontalAlignment: Text.AlignHCenter
            text: modelData
            foreground: root.foreground
            fontFamily: root.fontFamily
          }
        }
      }
    }
  }

  // A pod, endpoint or volume: glyph, name over a detail line, and a value
  // at the end. The row reaches into the gutter; its glyph sits on the
  // panel's edge and every name after it on one line.
  component Row_: CursorSurface {
    id: row

    property int rowIndex: 0
    property string glyphText: ""
    property color glyphColor: root.foreground
    property string title: ""
    property string meta: ""
    property color metaColor: root.dim
    property string trailing: ""
    property color trailingColor: root.foreground
    // "stop" or "start" when the row offers that action; confirming while it
    // waits for a yes.
    property string actionKind: ""
    property bool confirming: false
    // A running pod's usage (see Runpod.podUsage), drawn as two rings the
    // way Runpod's console draws them; null draws none.
    property var usage: null

    signal actionClicked

    x: -root.gutter
    width: (parent ? parent.width : 0) + 2 * root.gutter
    // Gauges stand a hair taller than a name over its detail line, so a
    // row with gauges takes a little less padding and matches the rest.
    implicitHeight: rowBody.implicitHeight + (row.usage !== null && !row.confirming ? Style.space(10) : Style.space(12))
    hasCursor: root.cursor === row.rowIndex
    foreground: root.foreground

    // Hover follows the pointer over the action button too, so the cursor
    // stays on the row while it is pressed.
    HoverHandler {
      cursorShape: Qt.PointingHandCursor
      onHoveredChanged: {
        if (hovered)
          root.cursor = row.rowIndex;
        else if (root.cursor === row.rowIndex)
          root.cursor = -1;
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.activate(row.rowIndex)
    }

    RowLayout {
      id: rowBody

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: root.gutter
      anchors.rightMargin: root.gutter
      spacing: Style.space(10)

      // A fixed-width glyph column, so names line up whichever icon a row has.
      Text {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: Style.space(14)
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: row.glyphText
        color: row.glyphColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: row.title
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.weight: Font.Medium
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          visible: row.meta !== ""
          textFormat: Text.PlainText
          text: row.meta
          color: row.metaColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      // Two gauges under the list's LOAD and MEM heads: what the pod
      // computes with (its GPU, or its CPU on a CPU pod) and that
      // computer's memory (VRAM, or RAM). All four are on its page.
      RowLayout {
        Layout.alignment: Qt.AlignVCenter
        visible: row.usage !== null && !row.confirming
        spacing: root.gaugeGap

        UsageRing {
          glyph: row.usage && row.usage.hasGpu ? root.glyphGpu : root.glyphCpu
          value: row.usage ? (row.usage.hasGpu ? row.usage.gpu : row.usage.cpu) : null
        }

        UsageRing {
          glyph: row.usage && row.usage.hasGpu ? root.glyphVram : root.glyphMemory
          value: row.usage ? (row.usage.hasGpu ? row.usage.gpuMemory : row.usage.memory) : null
        }
      }

      Text {
        Layout.alignment: Qt.AlignVCenter
        // A pod with rings shows them in place of its price, which its own
        // page and the spend rate still give.
        visible: row.trailing !== "" && !row.confirming && row.usage === null
        textFormat: Text.PlainText
        text: row.trailing
        color: row.trailingColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      // Stop or start: a glyph while the row has the cursor, the word itself
      // while it waits for a yes, so a second click confirms.
      Rectangle {
        Layout.alignment: Qt.AlignVCenter
        visible: row.actionKind !== "" && (row.hasCursor || row.confirming)
        implicitWidth: actionLabel.implicitWidth + Style.space(12)
        implicitHeight: actionLabel.implicitHeight + Style.space(6)
        radius: Style.space(4)
        color: actionArea.containsMouse || row.confirming ? Util.alpha(root.foreground, 0.12) : "transparent"
        border.width: 1
        border.color: Util.alpha(row.actionKind === "stop" && row.confirming ? root.urgent : root.foreground, 0.35)

        Text {
          id: actionLabel

          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: row.confirming ? strings.t("button." + row.actionKind) : (row.actionKind === "stop" ? root.glyphStop : root.glyphStart)
          color: row.actionKind === "stop" && row.confirming ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: actionArea

          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: row.actionClicked()
        }
      }
    }
  }

  // One share of a running pod, as Runpod's console draws it: a gauge open
  // at the bottom that fills with the share, what it measures in its upper
  // half and the percent in its lower half. A share Runpod did not give
  // draws an empty gauge and a dash.
  component UsageRing: Item {
    id: usageRing

    property string glyph: ""
    property var value: null
    property real shown: usageRing.value === null ? 0 : usageRing.value
    property real size: root.gaugeSize
    readonly property real stroke: Math.max(2, usageRing.size / 14)
    readonly property real radius: (usageRing.size - usageRing.stroke) / 2
    // The gauge runs clockwise from lower left to lower right, leaving a
    // quarter open at the bottom.
    readonly property real startAngle: 135
    readonly property real span: 270

    implicitWidth: usageRing.size
    implicitHeight: usageRing.size

    Behavior on shown {
      NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic }
    }

    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer

      ShapePath {
        strokeColor: Util.alpha(root.foreground, 0.16)
        strokeWidth: usageRing.stroke
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap

        PathAngleArc {
          centerX: usageRing.size / 2
          centerY: usageRing.size / 2
          radiusX: usageRing.radius
          radiusY: usageRing.radius
          startAngle: usageRing.startAngle
          sweepAngle: usageRing.span
        }
      }

      ShapePath {
        // Quiet until the share is high, so colour means busy.
        strokeColor: usageRing.shown < 0.5 ? "transparent" : usageRing.value !== null && usageRing.value >= root.busyPercent ? root.accent : Util.mix(root.foreground, root.surface, 0.45)
        strokeWidth: usageRing.stroke
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap

        PathAngleArc {
          centerX: usageRing.size / 2
          centerY: usageRing.size / 2
          radiusX: usageRing.radius
          radiusY: usageRing.radius
          startAngle: usageRing.startAngle
          sweepAngle: usageRing.span * Math.max(0, Math.min(100, usageRing.shown)) / 100
        }
      }
    }

    // Centred on its ink, not its box, as the bar's own icons are.
    OpticalGlyph {
      x: (usageRing.size - width) / 2
      y: usageRing.size * 0.37 - height / 2
      width: usageRing.size * 0.34
      height: usageRing.size * 0.34
      text: usageRing.glyph
      fontFamily: root.fontFamily
      fontSize: Style.font.body
      paintedSize: usageRing.size * 0.28
      color: Util.alpha(root.foreground, 0.8)
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      y: usageRing.size * 0.69 - height / 2
      textFormat: Text.PlainText
      text: usageRing.value === null ? "–" : strings.t("usage.percent").arg(Commons.I18n.formatNumber(usageRing.value))
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Math.max(9, Math.round(usageRing.size * 0.26))
    }
  }

  // One GPU on one line: name, memory, the console's stock meter and the
  // Secure Cloud price. On the overview Community Cloud's price shows on the
  // row in hand; on the Deploy page (board) it has a column of its own.
  component GpuLine: CursorSurface {
    id: line

    property int rowIndex: 0
    property var gpu: ({})
    property bool board: false
    readonly property bool soldOut: line.gpu.stock === "none"

    x: -root.gutter
    width: (parent ? parent.width : 0) + 2 * root.gutter
    implicitHeight: lineBody.implicitHeight + Style.space(12)
    hasCursor: root.cursor === line.rowIndex
    foreground: root.foreground

    HoverHandler {
      cursorShape: Qt.PointingHandCursor
      onHoveredChanged: {
        if (hovered)
          root.cursor = line.rowIndex;
        else if (root.cursor === line.rowIndex)
          root.cursor = -1;
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.activate(line.rowIndex)
    }

    RowLayout {
      id: lineBody

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: root.gutter
      anchors.rightMargin: root.gutter
      spacing: Style.space(8)

      Text {
        Layout.preferredWidth: line.board ? -1 : Style.space(84)
        Layout.fillWidth: line.board
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: line.gpu.name || ""
        color: line.soldOut ? root.dim : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
      }

      Text {
        Layout.fillWidth: !line.board
        Layout.preferredWidth: line.board ? Style.space(48) : -1
        horizontalAlignment: line.board ? Text.AlignRight : Text.AlignLeft
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: {
          var parts = [];
          if (line.gpu.memory !== null && line.gpu.memory !== undefined)
            parts.push(strings.t("gpu.memory").arg(Commons.I18n.formatNumber(line.gpu.memory)));
          if (!line.board && line.hasCursor && line.gpu.community !== null)
            parts.push(strings.t("gpu.community").arg(Commons.I18n.formatNumber(line.gpu.community, 2)));
          return parts.join(" · ");
        }
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      StockMeter {
        Layout.alignment: Qt.AlignVCenter
        visible: !line.soldOut
        filled: Runpod.stockBars(line.gpu.stock)
      }

      Caption {
        visible: line.soldOut
        text: strings.t("stock.none")
        color: root.urgent
      }

      Text {
        Layout.preferredWidth: line.board ? root.priceColumn : -1
        horizontalAlignment: Text.AlignRight
        textFormat: Text.PlainText
        text: line.gpu.price === null || line.gpu.price === undefined || line.gpu.communityOnly ? "—" : root.perHour(line.gpu.price)
        color: line.soldOut || line.gpu.communityOnly ? root.dim : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        Layout.preferredWidth: root.priceColumn
        visible: line.board
        horizontalAlignment: Text.AlignRight
        textFormat: Text.PlainText
        text: line.gpu.communityOnly ? root.perHour(line.gpu.price) : line.gpu.community !== null && line.gpu.community !== undefined ? root.perHour(line.gpu.community) : "—"
        color: line.soldOut ? root.dim : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  // A name and an amount over a thin bar of its share of the largest, for
  // ranking what cost the most.
  component BarRow: CursorSurface {
    id: barRow

    property int rowIndex: 0
    property string title: ""
    property color titleColor: root.foreground
    property string value: ""
    property real fraction: 0

    x: -root.gutter
    width: (parent ? parent.width : 0) + 2 * root.gutter
    implicitHeight: barBody.implicitHeight + Style.space(14)
    hasCursor: root.cursor === barRow.rowIndex
    foreground: root.foreground

    HoverHandler {
      cursorShape: Qt.PointingHandCursor
      onHoveredChanged: {
        if (hovered)
          root.cursor = barRow.rowIndex;
        else if (root.cursor === barRow.rowIndex)
          root.cursor = -1;
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.activate(barRow.rowIndex)
    }

    Column {
      id: barBody

      x: root.gutter
      width: parent.width - 2 * root.gutter
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(5)

      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: barRow.title
          color: barRow.titleColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.Medium
        }

        Text {
          textFormat: Text.PlainText
          text: barRow.value
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }

      Rectangle {
        width: parent.width
        height: Style.space(4)
        radius: height / 2
        color: Util.alpha(root.foreground, 0.08)

        Rectangle {
          width: Math.max(height, parent.width * Math.max(0, Math.min(1, barRow.fraction)))
          height: parent.height
          radius: height / 2
          color: root.accent
        }
      }
    }
  }

  // One bar per UTC day; days still to come are a faint tick on the
  // baseline, and a day that cost nothing a slightly stronger one. Today is in the accent. Stacked, each
  // bar splits into pods, serverless and storage, in kindColors. With a
  // series it draws those values (one pod's) instead of the day totals.
  // hovered is the day under the pointer; picked fires on a click.
  component DayBars: Item {
    id: bars

    property var days: []
    property var series: null
    property real max: 0
    property int todayIndex: -1
    property int selected: -1
    property bool stacked: false
    property int hovered: -1
    readonly property int shown: bars.hovered >= 0 ? bars.hovered : bars.selected
    readonly property real slot: bars.days.length > 0 ? bars.width / bars.days.length : 0
    readonly property real gap: Math.max(1, Math.min(Style.space(2), bars.slot * 0.3))

    signal picked(int index)

    function valueAt(index) {
      return bars.series ? (bars.series[index] || 0) : (bars.days[index] ? bars.days[index].total : 0);
    }

    // Heights of the three parts of a stacked bar, bottom up, each at least
    // a pixel when it cost something, with a pixel of surface between them.
    function stack(day) {
      var values = [day.pods, day.serverless, day.storage], out = [], y = bars.height;
      for (var i = 0; i < 3; i++) {
        var h = values[i] > 0 && bars.max > 0 ? Math.max(1, values[i] / bars.max * bars.height) : 0;
        if (h > 0 && y < bars.height)
          y -= 1;
        y -= h;
        out.push({
          y: y,
          h: h
        });
      }
      return out;
    }

    Repeater {
      model: bars.days.length

      Item {
        id: slotItem

        required property int index
        readonly property var day: bars.days[index]
        readonly property real value: bars.valueAt(index)
        readonly property bool dimmed: bars.hovered >= 0 && bars.hovered !== index

        x: index * bars.slot + bars.gap / 2
        width: Math.max(1, bars.slot - bars.gap)
        height: bars.height
        // On the stacked chart only the day in hand and today stand at full
        // strength, as on a pod's chart, where they alone take the accent.
        opacity: bars.stacked && slotItem.index !== bars.shown && slotItem.index !== bars.todayIndex ? 0.4 : slotItem.dimmed ? 0.6 : 1

        Rectangle {
          anchors.bottom: parent.bottom
          width: parent.width
          height: Math.max(1, Style.space(2))
          radius: height / 2
          visible: slotItem.value <= 0
          color: Util.alpha(root.foreground, slotItem.day && slotItem.day.future ? 0.07 : 0.16)
        }

        Rectangle {
          anchors.bottom: parent.bottom
          width: parent.width
          visible: !bars.stacked && slotItem.value > 0
          height: bars.max > 0 ? Math.max(Style.space(2), slotItem.value / bars.max * bars.height) : 0
          radius: Math.min(width / 2, Style.space(2))
          color: slotItem.index === bars.todayIndex || slotItem.index === bars.shown ? root.accent : Util.mix(root.foreground, root.surface, 0.55)
        }

        Repeater {
          model: bars.stacked && slotItem.value > 0 ? bars.stack(slotItem.day) : []

          Rectangle {
            required property var modelData
            required property int index

            y: modelData.y
            width: slotItem.width
            height: modelData.h
            visible: modelData.h > 0
            radius: Math.min(width / 2, Style.space(2), height / 2)
            color: root.kindColors[index]
          }
        }
      }
    }

    // A ring under the day in hand on the stacked chart, so the keyboard's
    // choice shows when nothing is hovered.
    Rectangle {
      visible: bars.stacked && bars.shown >= 0
      x: bars.shown * bars.slot + bars.gap / 2
      y: bars.height + Style.space(3)
      width: Math.max(1, bars.slot - bars.gap)
      height: Math.max(1, Style.space(2))
      radius: height / 2
      color: root.foreground
    }

    HoverHandler {
      id: barHover

      onPointChanged: {
        if (!barHover.hovered || bars.slot <= 0)
          return;
        bars.hovered = Math.max(0, Math.min(bars.days.length - 1, Math.floor(barHover.point.position.x / bars.slot)));
      }
      onHoveredChanged: if (!hovered)
        bars.hovered = -1
    }

    TapHandler {
      enabled: bars.stacked
      onTapped: function (eventPoint) {
        if (bars.slot > 0)
          bars.picked(Math.max(0, Math.min(bars.days.length - 1, Math.floor(eventPoint.position.x / bars.slot))));
      }
    }
  }

  // Shares over the last two hours (24 five-minute slots) on one 0-100%
  // graph, each a line, memory fainter than compute. A legend above names
  // each with its value; a time axis below runs from the first read to now.
  // Under the pointer the legend gives that moment's values, a rule and dots
  // mark it, and its time shows on the axis. Nothing in it changes size, so
  // hovering never moves the panel.
  component UsageLines: Column {
    id: lines

    property var series: []
    property int hovered: -1
    readonly property int slots: 24
    readonly property real lastSlot: Math.floor(root.loadedAt / 300000) * 300000
    // The first slot any share has a read in: the graph starts there.
    readonly property int first: {
      var f = lines.slots - 1;
      for (var k = 0; k < lines.series.length; k++)
        for (var i = 0; i < lines.slots; i++)
          if (lines.series[k][1][i] !== null) {
            f = Math.min(f, i);
            break;
          }
      return f;
    }
    readonly property int cellCount: 4

    function slotTime(i) {
      return root.timeLabel(lines.lastSlot - (lines.slots - 1 - i) * 300000);
    }

    spacing: Style.space(8)

    // The legend: one fixed cell per share.
    Row {
      width: lines.width

      Repeater {
        model: lines.series

        Item {
          required property var modelData

          width: lines.width / lines.cellCount
          height: legendName.implicitHeight

          Rectangle {
            id: swatch

            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(10)
            height: Style.space(2)
            radius: height / 2
            color: root.seriesColor(modelData)
          }

          Text {
            id: legendName

            x: swatch.width + Style.space(6)
            textFormat: Text.PlainText
            text: strings.t(modelData[0])
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Text {
            readonly property var v: lines.hovered >= 0 ? modelData[1][lines.hovered] : modelData[2]
            x: legendName.x + legendName.implicitWidth + Style.space(5)
            textFormat: Text.PlainText
            text: v === null || v === undefined ? "–" : strings.t("usage.percent").arg(Commons.I18n.formatNumber(v))
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }

    Item {
      id: plot

      width: lines.width
      height: Style.space(60)
      readonly property real inset: Style.space(3)
      readonly property real step: lines.first < lines.slots - 1 ? plot.width / (lines.slots - 1 - lines.first) : 0

      function px(i) {
        return lines.first < lines.slots - 1 ? (i - lines.first) * plot.step : plot.width;
      }
      function py(v) {
        return plot.inset + (1 - v / 100) * (plot.height - 2 * plot.inset);
      }
      // A series as runs of points from the first slot on, split where a
      // slot has no read.
      function runs(values) {
        var out = [], run = [];
        for (var i = lines.first; i < values.length; i++) {
          if (values[i] === null) {
            if (run.length > 0)
              out.push(run);
            run = [];
          } else {
            run.push(Qt.point(plot.px(i), plot.py(values[i])));
          }
        }
        if (run.length > 0)
          out.push(run);
        // A lone read is a run of one point: draw it as a short dash.
        return out.map(function (r) {
          return r.length === 1 ? [Qt.point(r[0].x - 1, r[0].y), Qt.point(r[0].x + 1, r[0].y)] : r;
        });
      }

      // 0 and 50%, faint.
      Repeater {
        model: [0, 50]

        Rectangle {
          required property var modelData
          y: Math.round(plot.py(modelData))
          width: plot.width
          height: 1
          color: Util.alpha(root.foreground, modelData === 0 ? 0.16 : 0.07)
        }
      }

      Repeater {
        model: lines.series

        Shape {
          required property var modelData

          anchors.fill: parent
          preferredRendererType: Shape.CurveRenderer

          ShapePath {
            strokeColor: root.seriesColor(modelData)
            strokeWidth: Style.space(2)
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"

            PathMultiline {
              paths: plot.runs(modelData[1])
            }
          }
        }
      }

      // The moment under the pointer: a rule, and a dot on each share.
      Rectangle {
        visible: lines.hovered >= 0
        x: Math.round(plot.px(Math.max(lines.first, lines.hovered)))
        width: 1
        height: plot.height
        color: Util.alpha(root.foreground, 0.3)
      }

      Repeater {
        model: lines.hovered >= 0 ? lines.series : []

        Rectangle {
          required property var modelData
          readonly property var v: modelData[1][lines.hovered]

          visible: v !== null && v !== undefined
          width: Style.space(7)
          height: width
          radius: width / 2
          x: plot.px(lines.hovered) - width / 2
          y: plot.py(v || 0) - height / 2
          color: root.seriesColor(modelData)
          border.width: Style.space(2)
          border.color: root.surface
        }
      }

      HoverHandler {
        id: linesHover

        onPointChanged: {
          if (!linesHover.hovered)
            return;
          lines.hovered = plot.step > 0 ? Math.max(lines.first, Math.min(lines.slots - 1, lines.first + Math.round(linesHover.point.position.x / plot.step))) : lines.slots - 1;
        }
        onHoveredChanged: if (!hovered)
          lines.hovered = -1
      }
    }

    // The time axis: the first read's time and "now", or under the pointer
    // its own time, at the rule.
    Item {
      width: lines.width
      height: axisStart.implicitHeight

      Caption {
        id: axisStart

        visible: lines.hovered < 0
        text: lines.slotTime(lines.first)
      }

      Caption {
        anchors.right: parent.right
        visible: lines.hovered < 0
        text: strings.t("usage.now")
      }

      Caption {
        visible: lines.hovered >= 0
        text: lines.hovered >= 0 ? lines.slotTime(lines.hovered) : ""
        x: Math.max(0, Math.min(parent.width - implicitWidth, plot.px(Math.max(lines.first, lines.hovered)) - implicitWidth / 2))
      }
    }
  }

  // One whole split into what it went to, widths by amount, a little surface
  // between the parts; a part that cost nothing draws nothing.
  component SplitBar: Item {
    id: split

    property var amounts: [0, 0, 0]
    readonly property real total: split.amounts.reduce(function (a, b) {
      return a + b;
    }, 0)
    readonly property var parts: {
      var out = [], count = 0, gap = Style.space(2);
      for (var i = 0; i < split.amounts.length; i++)
        if (split.amounts[i] > 0.005)
          count++;
      var room = split.width - gap * Math.max(0, count - 1), x = 0;
      for (var k = 0; k < split.amounts.length; k++) {
        if (!(split.amounts[k] > 0.005) || split.total <= 0)
          continue;
        var w = Math.max(split.height, room * split.amounts[k] / split.total);
        out.push({
          x: x,
          w: w,
          kind: k
        });
        x += w + gap;
      }
      // The rounding floor can push the last part past the end; pull every
      // part back in proportion.
      var over = x - gap - split.width;
      if (over > 0 && out.length > 0) {
        var scale = (split.width - gap * (out.length - 1)) / (x - gap * out.length);
        x = 0;
        for (var j = 0; j < out.length; j++) {
          out[j].w *= scale;
          out[j].x = x;
          x += out[j].w + gap;
        }
      }
      return out;
    }

    height: Style.space(6)

    Repeater {
      model: split.parts

      Rectangle {
        required property var modelData

        x: modelData.x
        width: modelData.w
        height: split.height
        radius: height / 2
        color: root.kindColors[modelData.kind]
      }
    }
  }

  // The legend for SplitBar and the stacked chart: a swatch, the kind and
  // its amount, for each kind that cost something (or every kind, showAll).
  component KindLegend: Flow {
    id: legend

    property var amounts: [0, 0, 0]
    property bool showAll: false

    spacing: Style.space(12)

    Repeater {
      model: 3

      Row {
        required property int index

        visible: legend.showAll || legend.amounts[index] > 0.005
        spacing: Style.space(5)

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(7)
          height: width
          radius: width / 2
          color: root.kindColors[index]
        }

        Caption {
          text: strings.t(root.kindKeys[index]).arg(root.money(legend.amounts[index] || 0))
          color: legend.amounts[index] > 0.005 ? root.foreground : root.dim
        }
      }
    }
  }

  component Caption: Text {
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }

  component EmptyLine: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.Wrap
  }

  // A headline number over its small label. With opensPage it opens the
  // Billing page, as the balance in the console's top bar opens Billing.
  component Stat: Item {
    id: stat

    property string label: ""
    property string value: ""
    property color valueColor: root.foreground
    property bool opensPage: false

    implicitHeight: statColumn.implicitHeight

    Column {
      id: statColumn

      width: parent.width
      spacing: Style.space(2)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: stat.value
        color: stat.valueColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        font.bold: true
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: stat.label
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1
      }
    }

    MouseArea {
      width: statColumn.implicitWidth
      height: statColumn.implicitHeight
      enabled: stat.opensPage
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openPage("billing")
    }
  }

  // Runpod's stock level as the console draws it, three bars filled from the
  // left (high 3, medium 2, low 1), in the theme's accent.
  component StockMeter: Row {
    property int filled: 0

    spacing: Style.space(3)

    Repeater {
      model: 3

      Rectangle {
        required property int index

        width: Style.space(10)
        height: Style.space(4)
        radius: height / 2
        color: index < parent.filled ? root.accent : Util.alpha(root.foreground, 0.15)
      }
    }
  }

  // A label and its value on one line, as Dropbox's panel lays them out.
  component InfoPair: RowLayout {
    property string label: ""
    property string value: ""
    property color valueColor: root.foreground

    width: parent ? parent.width : 0
    spacing: Style.space(12)

    Text {
      textFormat: Text.PlainText
      text: parent.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      Layout.fillWidth: true
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: parent.value
      color: parent.valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideMiddle
    }
  }
}

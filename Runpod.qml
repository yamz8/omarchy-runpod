import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Runpod.js" as Runpod

// A Runpod account from the Omarchy bar. The icon sits on the bar, with the
// spend rate while pods run (or the balance, or nothing, by barLabel), and it
// turns the urgent colour when the balance is low or a pod has failed.
//
// The panel looks like Omarchy's own (hero, rule, sections of rows, the
// theme's colours) and speaks the console's language. It opens on an
// overview: balance, spend rate and how long the balance lasts, then Pods,
// Serverless, Storage and Billing (with this month's spend by day), and,
// while nothing runs, the common GPUs. Enter or a click on a pod, on Billing
// or on a GPU opens a page of its own inside the panel; Esc or Backspace
// comes back. Serverless and storage rows open their console pages.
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

  readonly property int refreshMinutes: Math.max(0, Math.min(120, Math.round(Number(setting("refreshMinutes", 5)) || 0)))
  readonly property int lowBalance: Math.max(0, Math.min(10000, Math.round(Number(setting("lowBalance", 5)) || 0)))
  readonly property string barMode: String(setting("barLabel", "Spend rate"))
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
  readonly property string glyphBack: Commons.I18n.rightToLeft ? "\u{F0054}" : "\u{F004D}"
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
  readonly property bool busy: request.running
  // A list that failed to load still shows its section, to say so.
  readonly property bool podsFailed: root.loaded && root.summary.pods === null
  readonly property bool endpointsFailed: root.loaded && root.summary.endpoints === null
  readonly property bool volumesFailed: root.loaded && root.summary.volumes === null
  readonly property bool showPods: root.pods.length > 0 || root.podsFailed
  readonly property bool showEndpoints: root.endpoints.length > 0 || root.endpointsFailed
  readonly property bool showVolumes: root.volumes.length > 0 || root.volumesFailed
  readonly property bool showSpent: root.loaded && root.summary.spentMonth !== null
  // GPU prices help in choosing what to start, so they show while nothing
  // runs; with pods up the overview is about those instead.
  readonly property bool showGpus: root.loaded && root.summary.gpus.length > 0 && root.summary.runningPods === 0
  // Nothing below the headline numbers at all: say so in one line, rather
  // than end the card on a rule.
  readonly property bool showNothing: root.loaded && !root.showSpent && !root.showPods && !root.showEndpoints && !root.showVolumes && !root.showGpus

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
  readonly property var pagePodMonth: root.pagePod ? Runpod.podMonth(root.month, root.pagePod.id) : null
  readonly property string pageUrl: root.page === "billing" ? root.billingUrl : root.page === "pod" ? root.podsUrl : root.page === "deploy" ? root.deployUrl : root.homeUrl
  // The day the Billing page reads out: today until an arrow key or the
  // pointer picks another.
  property int selectedDay: -1

  // The keyboard cursor over the rows of the page in view. -1 until an arrow
  // key or the pointer picks one. On the overview the rows run pods,
  // serverless endpoints, volumes, billing, then the GPUs.
  property int cursor: -1
  readonly property int volumeStart: root.pods.length + root.endpoints.length
  readonly property int billingIndex: root.showSpent ? root.volumeStart + root.volumes.length : -1
  readonly property int gpuStart: root.volumeStart + root.volumes.length + (root.showSpent ? 1 : 0)
  readonly property bool pageHasAction: root.allowActions && root.pagePod !== null && Runpod.podAction(root.pagePod) !== "" && root.pagePod.id !== root.actionId
  readonly property int rowCount: {
    if (root.page === "billing")
      return root.month ? root.month.pods.length : 0;
    if (root.page === "pod")
      return root.pageHasAction ? 1 : 0;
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

  // Bars grow in once as the panel opens, from part of their height, never
  // from nothing; with animations off they are simply there.
  property real growth: 1

  // The row item at a cursor index on the page in view, to scroll it into
  // view.
  function rowItem(index) {
    if (root.page === "billing")
      return billPodRepeater.itemAt(index);
    if (root.page === "pod")
      return podActionRow;
    if (root.page === "deploy")
      return boardRepeater.itemAt(index);
    if (index < root.pods.length)
      return podRepeater.itemAt(index);
    if (index < root.pods.length + root.endpoints.length)
      return endpointRepeater.itemAt(index - root.pods.length);
    if (index < root.volumeStart + root.volumes.length)
      return volumeRepeater.itemAt(index - root.volumeStart);
    if (index === root.billingIndex)
      return billingRow;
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

  // A day of this month ("Dec 9"), and the month's name, in the user's
  // language. Noon UTC keeps the date the same in every time zone that
  // matters here; Runpod's days are UTC days.
  function dayLabel(index) {
    if (!root.month)
      return "";
    return new Date(Date.UTC(root.month.year, root.month.month - 1, index + 1, 12)).toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "MMM d");
  }

  function monthLabel() {
    if (!root.month)
      return "";
    return new Date(Date.UTC(root.month.year, root.month.month - 1, 15, 12)).toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "MMMM");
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
    if (root.month && (root.selectedDay < 0 || root.selectedDay >= root.month.today))
      root.selectedDay = root.month.today - 1;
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
    if (root.month)
      root.selectedDay = root.month.today - 1;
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
      root.openUrl(root.serverlessUrl);
    else if (index < root.volumeStart + root.volumes.length)
      root.openUrl(root.storageUrl);
    else if (index === root.billingIndex)
      root.openPage("billing");
    else
      root.openPage("deploy", "", root.boardIndex(root.summary.gpus[index - root.gpuStart].name));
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
    if (root.page === "billing" && root.month && (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_H || event.key === Qt.Key_L)) {
      var step = (event.key === Qt.Key_Left || event.key === Qt.Key_H) ? -1 : 1;
      if (Commons.I18n.rightToLeft)
        step = -step;
      root.selectedDay = Math.max(0, Math.min(root.month.today - 1, root.selectedDay + step));
      return true;
    }
    if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
      if (root.rowCount > 0)
        root.cursor = Math.min(root.rowCount - 1, root.cursor + 1);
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
    if (root.summary.runningPods > 0)
      return strings.tn("hero.running", root.summary.runningPods).arg(Commons.I18n.formatNumber(root.summary.runningPods)).arg(root.timeLabel(root.loadedAt));
    return strings.t("hero.updated").arg(root.timeLabel(root.loadedAt));
  }

  readonly property string heroTitle: root.page === "billing" ? strings.t("page.billing") : root.page === "deploy" ? strings.t("page.deploy") : root.page === "pod" ? (root.pagePod ? root.pagePod.name : root.pageId) : strings.t("hero.title")
  readonly property string heroMeta: {
    if (root.page === "billing")
      return strings.t("page.billingMeta").arg(root.monthLabel()).arg(root.timeLabel(root.loadedAt));
    if (root.page === "deploy")
      return strings.t("page.deployMeta");
    if (root.page === "pod")
      return root.pagePod ? root.podSummary(root.pagePod) : "";
    return root.overviewMeta;
  }

  // What this month's spend went to: amounts per kind, in the console's
  // order, and whether more than one kind cost something (only then is a
  // split worth drawing).
  readonly property var kindAmounts: root.loaded ? [root.summary.monthPods || 0, root.summary.monthServerless || 0, root.summary.monthStorage || 0] : [0, 0, 0]
  readonly property bool showSplit: root.kindAmounts.filter(function (v) {
    return v > 0.005;
  }).length > 1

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
    return pod ? pod.name : strings.t("card.removedPod");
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
      grow.restart();
      root.refresh();
    }
  }
  Component.onCompleted: root.refresh()

  NumberAnimation {
    id: grow

    target: root
    property: "growth"
    from: 0.35
    to: 1
    duration: Style.duration(240)
    easing.type: Easing.OutCubic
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
    contentHeight: popout.fittedContentHeight(content.implicitHeight, Style.space(680))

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
          iconComponent: root.page === "" ? markIcon : backIcon

          // One control in the corner, as the built-in panels have: the
          // console page for what is in view.
          trailingControl: Component {
            HeroButton {
              glyph: root.glyphOpen
              tooltip: strings.t("button.console")
              fontFamily: root.fontFamily
              onClicked: root.openUrl(root.pageUrl)
            }
          }
        }

        PanelSeparator {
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

          // Headline numbers. Shown from the first open, as dim dashes until
          // the account loads, so the card has its shape at once. The third
          // says how long the balance lasts while something spends, and
          // what this month cost while nothing does.
          Row {
            width: parent.width
            visible: root.loaded || root.errorCode === ""

            Stat {
              width: parent.width / 3
              label: strings.t("stat.balance")
              value: root.summary.balance === null ? "—" : root.money(root.summary.balance)
              valueColor: !root.loaded ? root.dim : root.summary.lowBalance ? root.urgent : root.foreground
              url: root.loaded ? root.billingUrl : ""
            }

            Stat {
              width: parent.width / 3
              label: strings.t("stat.rate")
              value: !root.loaded ? "—" : root.summary.spending ? root.perHour(root.summary.spendPerHr) : strings.t("stat.idle")
              valueColor: root.summary.spending ? root.foreground : root.dim
            }

            Stat {
              readonly property bool runway: root.summary.hoursLeft !== null

              width: parent.width / 3
              label: runway || !root.showSpent ? strings.t("stat.left") : strings.t("stat.month")
              value: runway ? root.lastingText(root.summary.hoursLeft) : root.showSpent ? root.money(root.summary.spentMonth) : "—"
              valueColor: runway ? root.levelColor(Runpod.runwayLevel(root.summary.hoursLeft, root.summary.lowBalance)) : root.showSpent ? root.foreground : root.dim
            }
          }

          PanelSeparator {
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
                meta: modelData.workersMin !== null && modelData.workersMax !== null ? strings.t("card.workers").arg(Commons.I18n.formatNumber(modelData.workersMin)).arg(Commons.I18n.formatNumber(modelData.workersMax)) : ""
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
                meta: [modelData.size !== null ? strings.t("volume.size").arg(Commons.I18n.formatNumber(modelData.size)) : "", modelData.dataCenter, modelData.highPerformance ? strings.t("volume.fast") : ""].filter(function (s) {
                  return s !== "";
                }).join(" · ")
                trailing: modelData.monthly !== null ? root.perMonth(modelData.monthly) : ""
              }
            }
          }

          // ── Billing ────────────────────────────────────────────────────
          // After what costs money now, as Billing follows the resources in
          // the console's sidebar: this month by day, and what it went to.
          // The whole block opens the Billing page.
          Section {
            visible: root.showSpent
            title: strings.t("card.billing")
            // The month's total sits in the header while the headline
            // numbers are busy with how long the balance lasts.
            value: root.summary.hoursLeft !== null && root.showSpent ? strings.t("card.monthTotal").arg(root.money(root.summary.spentMonth)) : ""

            CursorSurface {
              id: billingRow

              x: -root.gutter
              width: parent.width + 2 * root.gutter
              hasCursor: root.cursor === root.billingIndex
              foreground: root.foreground
              implicitHeight: billingBody.implicitHeight + Style.space(14)

              HoverHandler {
                cursorShape: Qt.PointingHandCursor
                onHoveredChanged: {
                  if (hovered)
                    root.cursor = root.billingIndex;
                  else if (root.cursor === root.billingIndex)
                    root.cursor = -1;
                }
              }

              MouseArea {
                anchors.fill: parent
                onClicked: root.activate(root.billingIndex)
              }

              Column {
                id: billingBody

                x: root.gutter
                width: parent.width - 2 * root.gutter
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)

                DayBars {
                  id: overviewBars

                  width: parent.width
                  height: Style.space(34)
                  visible: root.month !== null
                  days: root.month ? root.month.days : []
                  max: root.month ? root.month.max : 0
                  todayIndex: root.month ? root.month.today - 1 : -1
                }

                // Under the chart: the day under the pointer, or the month
                // and today's spend (left out while it is nothing).
                RowLayout {
                  width: parent.width
                  visible: root.month !== null
                  spacing: Style.space(8)

                  Caption {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: overviewBars.hovered >= 0 ? strings.t("card.dayValue").arg(root.dayLabel(overviewBars.hovered)).arg(root.money(root.month.days[overviewBars.hovered].total)) : root.monthLabel()
                    color: overviewBars.hovered >= 0 ? root.foreground : root.dim
                  }

                  Caption {
                    visible: overviewBars.hovered < 0 && root.summary.spentToday !== null && root.summary.spentToday > 0.005
                    text: strings.t("card.todayValue").arg(root.money(root.summary.spentToday || 0))
                    color: root.foreground
                  }
                }

                SplitBar {
                  width: parent.width
                  visible: root.showSplit
                  amounts: root.kindAmounts
                }

                KindLegend {
                  width: parent.width
                  visible: root.showSplit
                  amounts: root.kindAmounts
                }

                // Runpod's billing runs about an hour behind, so a pod that
                // just started is not in today yet. Said while something is
                // spending, when that gap shows.
                Caption {
                  width: parent.width
                  wrapMode: Text.Wrap
                  visible: root.summary.spending
                  text: strings.t("card.billingLag")
                }
              }
            }
          }

          // ── Deploy ─────────────────────────────────────────────────────
          // While nothing runs: the common GPUs as the console's Deploy page
          // shows them, one line each. Each opens the Deploy page, at that
          // GPU, with every other one.
          PanelSeparator {
            visible: root.showGpus && (root.showSpent || root.showPods || root.showEndpoints || root.showVolumes)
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

          Row {
            width: parent.width

            Stat {
              width: parent.width / 3
              label: strings.t("stat.month")
              value: root.showSpent ? root.money(root.summary.spentMonth) : "—"
            }

            Stat {
              width: parent.width / 3
              label: strings.t("stat.average")
              value: root.summary.dailyAverage !== null ? root.money(root.summary.dailyAverage) : "—"
            }

            Stat {
              width: parent.width / 3
              label: strings.t("stat.pace")
              value: root.summary.pace !== null ? root.money(root.summary.pace) : "—"
              valueColor: root.dim
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }

          Section {
            visible: root.month !== null
            title: strings.t("card.dailySpend").arg(root.monthLabel().toLocaleUpperCase())

            // The day in hand: the one under the pointer, else the one the
            // arrow keys picked, today to start with, and what it went to.
            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              readonly property int shown: bigBars.hovered >= 0 ? bigBars.hovered : root.selectedDay
              readonly property var day: root.month && shown >= 0 ? root.month.days[shown] : null

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: parent.day ? root.dayLabel(parent.shown) : ""
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                textFormat: Text.PlainText
                text: parent.day ? root.money(parent.day.total) : ""
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }
            }

            DayBars {
              id: bigBars

              width: parent.width
              height: Style.space(96)
              stacked: true
              days: root.month ? root.month.days : []
              max: root.month ? root.month.max : 0
              todayIndex: root.month ? root.month.today - 1 : -1
              selected: root.selectedDay
              onPicked: function (index) {
                root.selectedDay = index;
              }
            }

            // Day numbers under the chart, a week apart, as a quiet axis.
            Item {
              width: parent.width
              height: axisProbe.implicitHeight

              Caption {
                id: axisProbe

                visible: false
                text: "0"
              }

              Repeater {
                model: root.month ? [0, 7, 14, 21, root.month.count - 1] : []

                Caption {
                  required property var modelData

                  x: Math.max(0, Math.min(parent.width - implicitWidth, (modelData + 0.5) * bigBars.slot - implicitWidth / 2))
                  text: Commons.I18n.formatNumber(modelData + 1)
                }
              }
            }

            // What the day in hand went to, by kind, with its amounts.
            Caption {
              width: parent.width
              elide: Text.ElideRight
              readonly property int shown: bigBars.hovered >= 0 ? bigBars.hovered : root.selectedDay
              readonly property var day: root.month && shown >= 0 ? root.month.days[shown] : null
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

          Section {
            visible: root.showSpent
            title: strings.t("card.billing")
            value: root.showSpent ? strings.t("card.monthTotal").arg(root.money(root.summary.spentMonth)) : ""

            SplitBar {
              width: parent.width
              amounts: root.kindAmounts
            }

            KindLegend {
              width: parent.width
              amounts: root.kindAmounts
              showAll: true
            }
          }

          // What each pod cost this month, most first, as bars against the
          // most expensive one. A pod still on the account opens its page.
          Section {
            visible: root.month !== null && root.month.pods.length > 0
            title: strings.t("card.byPod")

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

          Caption {
            width: parent.width
            wrapMode: Text.Wrap
            text: strings.t("card.billingLag")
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

          Row {
            width: parent.width
            visible: root.pagePod !== null

            readonly property bool up: root.pagePod !== null && (root.pagePod.status === "running" || root.pagePod.status === "starting")

            Stat {
              width: parent.width / 3
              label: parent.up || !root.pagePod || root.pagePod.storageMonthly === null ? strings.t("stat.price") : strings.t("stat.disk")
              value: !root.pagePod ? "—" : parent.up && root.pagePod.costPerHr !== null ? root.perHour(root.pagePod.costPerHr) : root.pagePod.storageMonthly !== null ? root.perMonth(root.pagePod.storageMonthly) : root.pagePod.costPerHr !== null ? root.perHour(root.pagePod.costPerHr) : "—"
              valueColor: parent.up ? root.foreground : root.dim
            }

            Stat {
              width: parent.width / 3
              label: root.pagePod && root.pagePod.status === "running" && root.pagePod.uptime !== null ? strings.t("stat.uptime") : strings.t("stat.status")
              value: !root.pagePod ? "—" : root.pagePod.status === "running" && root.pagePod.uptime !== null ? root.uptimeText(root.pagePod.uptime, true) : strings.t("status." + root.pagePod.status)
              valueColor: root.pagePod ? (root.pagePod.status === "error" ? root.urgent : root.statusColor(root.pagePod.status)) : root.dim
            }

            Stat {
              width: parent.width / 3
              label: strings.t("stat.month")
              value: root.pagePodMonth ? root.money(root.pagePodMonth.total) : root.money(0)
              valueColor: root.pagePodMonth ? root.foreground : root.dim
            }
          }

          PanelSeparator {
            visible: root.pagePod !== null
            foreground: root.foreground
          }

          // Stop or start, asked first, as on the overview's rows.
          Row_ {
            id: podActionRow

            visible: root.pageHasAction || (root.pagePod !== null && (root.pagePod.id === root.actionId || root.pagePod.id === root.actionErrorId))
            rowIndex: 0
            glyphText: root.pagePod && Runpod.podAction(root.pagePod) === "start" ? root.glyphStart : root.glyphStop
            title: root.pagePod && Runpod.podAction(root.pagePod) === "start" ? strings.t("action.startTitle") : strings.t("action.stopTitle")
            meta: {
              var pod = root.pagePod;
              if (!pod)
                return "";
              if (pod.id === root.pendingId || pod.id === root.actionId || (pod.id === root.actionErrorId && root.actionError !== ""))
                return root.podMeta(pod);
              return Runpod.podAction(pod) === "start" ? (pod.costPerHr !== null ? strings.t("action.startHint").arg(root.perHour(pod.costPerHr)) : "") : strings.t("action.stopHint");
            }
            metaColor: root.pagePod ? root.podMetaColor(root.pagePod) : root.dim
            actionKind: root.pageHasAction ? Runpod.podAction(root.pagePod) : ""
            confirming: root.pagePod !== null && root.pagePod.id === root.pendingId
            onActionClicked: root.activate(0)
          }

          Section {
            visible: root.pagePod !== null && root.month !== null
            title: strings.t("card.podMonth").arg(root.monthLabel().toLocaleUpperCase())
            value: podBars.hovered >= 0 && root.pagePodMonth ? strings.t("card.dayValue").arg(root.dayLabel(podBars.hovered)).arg(root.money(root.pagePodMonth.days[podBars.hovered])) : ""

            DayBars {
              id: podBars

              width: parent.width
              height: Style.space(48)
              days: root.month ? root.month.days : []
              series: root.pagePodMonth ? root.pagePodMonth.days : null
              max: {
                var top = 0;
                if (root.pagePodMonth)
                  for (var i = 0; i < root.pagePodMonth.days.length; i++)
                    top = Math.max(top, root.pagePodMonth.days[i]);
                return top;
              }
              todayIndex: root.month ? root.month.today - 1 : -1
            }
          }

          Section {
            visible: root.pagePod !== null
            title: strings.t("card.details")

            Column {
              width: parent.width
              spacing: Style.space(4)

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.gpu")
                value: root.pagePod ? root.pagePod.gpu : ""
              }

              InfoPair {
                visible: root.pagePod !== null && root.pagePod.vcpus !== null && root.pagePod.memory !== null
                label: strings.t("detail.compute")
                value: root.pagePod && root.pagePod.vcpus !== null && root.pagePod.memory !== null ? strings.t("detail.computeValue").arg(Commons.I18n.formatNumber(root.pagePod.vcpus)).arg(Commons.I18n.formatNumber(root.pagePod.memory)) : ""
              }

              InfoPair {
                visible: root.pagePod !== null && root.pagePod.containerDisk !== null
                label: strings.t("detail.container")
                value: root.pagePod && root.pagePod.containerDisk !== null ? strings.t("volume.size").arg(Commons.I18n.formatNumber(root.pagePod.containerDisk)) : ""
              }

              InfoPair {
                visible: root.pagePod !== null && root.pagePod.volumeDisk !== null
                label: strings.t("detail.volume")
                value: {
                  var pod = root.pagePod;
                  if (!pod || pod.volumeDisk === null)
                    return "";
                  var size = strings.t("volume.size").arg(Commons.I18n.formatNumber(pod.volumeDisk));
                  return pod.storageMonthly !== null ? strings.t("detail.volumeStopped").arg(size).arg(root.perMonth(pod.storageMonthly)) : size;
                }
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.dataCenter")
                value: root.pagePod ? root.pagePod.dataCenter : ""
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.image")
                value: root.pagePod ? root.pagePod.image : ""
              }

              InfoPair {
                visible: value !== ""
                label: strings.t("detail.id")
                value: root.pagePod ? root.pagePod.id : ""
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
  component Section: Column {
    id: section

    property string title: ""
    property string value: ""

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

    signal actionClicked

    x: -root.gutter
    width: (parent ? parent.width : 0) + 2 * root.gutter
    implicitHeight: rowBody.implicitHeight + Style.space(12)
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

      Text {
        Layout.alignment: Qt.AlignVCenter
        visible: row.trailing !== "" && !row.confirming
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
          width: Math.max(height, parent.width * Math.max(0, Math.min(1, barRow.fraction)) * root.growth)
          height: parent.height
          radius: height / 2
          color: root.accent
        }
      }
    }
  }

  // This month by day, one bar per UTC day from the first to the last;
  // days still to come are a faint tick on the baseline, and a day that cost
  // nothing a slightly stronger one. Today is in the accent. Stacked, each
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
        var h = values[i] > 0 && bars.max > 0 ? Math.max(1, values[i] / bars.max * bars.height * root.growth) : 0;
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
        opacity: slotItem.dimmed ? 0.6 : 1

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
          height: bars.max > 0 ? Math.max(Style.space(2), slotItem.value / bars.max * bars.height * root.growth) : 0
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
        width: modelData.w * root.growth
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

  // A headline number over its small label. With a url it opens that page,
  // as the balance in the console's top bar opens Billing.
  component Stat: Item {
    id: stat

    property string label: ""
    property string value: ""
    property color valueColor: root.foreground
    property string url: ""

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
      enabled: stat.url !== ""
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openUrl(stat.url)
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

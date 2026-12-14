import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// GitHub contribution chart. The bar shows the GitHub mark; a click opens a
// card with the last year's contribution calendar, drawn in the theme's accent.
// github-contrib (Rust, source in ~/Development/omarchy-github-widget) finds credentials on its own (gh, $GH_TOKEN, git credential helper)
// and is re-run every refreshIntervalSec (default 10 min).
BarWidget {
  id: root
  moduleName: "alexx-avdeev.github"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property var snapshot: null
  property string errorKey: ""
  property bool popupOpen: false
  property var hoveredDay: null

  readonly property bool ready: snapshot !== null && snapshot.ok === true
  readonly property var weeks: ready && Array.isArray(snapshot.weeks) ? snapshot.weeks : []
  readonly property int refreshSec: {
    var v = root.settings && root.settings.refreshIntervalSec
    return Math.max(60, Math.min(3600, Number(v) || 600))
  }
  readonly property string fetcherPath: String(Qt.resolvedUrl("github-contrib")).replace(/^file:\/\//, "")
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)

  readonly property real gap: Style.space(3)
  readonly property real gutter: Style.space(30)
  readonly property int weekCount: Math.max(53, weeks.length)
  readonly property real chartWidth: gutter + weekCount * (Style.space(11) + gap)
  // Cells shrink rather than spill when the card can't be as wide as the chart.
  readonly property real step: Math.min(Style.space(11) + gap, (column.width - gutter) / weekCount)
  readonly property real cell: Math.max(4, step - gap)

  // Lets `omarchy-shell shell summon alexx-avdeev.github` (and hotkeys) open it.
  readonly property bool opened: popupOpen
  function open() { popupOpen = true; refresh() }
  function close() { popupOpen = false }
  function refresh() { if (!fetcher.running) fetcher.running = true }

  function levelColor(level) {
    if (level <= 0) return Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)
    var a = [0, 0.35, 0.6, 0.82, 1.0][Math.min(4, level)]
    return Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, a)
  }

  // Opens a pull request or GitHub page. Only github.com links get through, and
  // the URL goes to xdg-open as one argument, never through a shell.
  function openUrl(url) {
    var u = String(url || "")
    if (!/^https:\/\/github\.com\/[^\s]*$/.test(u)) return
    Quickshell.execDetached(["xdg-open", u])
    root.close()
  }

  // "now", "5m", "3h", "2d", or a short date for anything older than a month.
  function ago(iso) {
    var t = Date.parse(String(iso || ""))
    if (!isFinite(t)) return ""
    var minutes = Math.max(0, Math.floor((Date.now() - t) / 60000))
    if (minutes < 1) return strings.t("ago.now")
    if (minutes < 60) return strings.t("ago.m").arg(Commons.I18n.formatNumber(minutes))
    var hours = Math.floor(minutes / 60)
    if (hours < 24) return strings.t("ago.h").arg(Commons.I18n.formatNumber(hours))
    var days = Math.floor(hours / 24)
    if (days < 30) return strings.t("ago.d").arg(Commons.I18n.formatNumber(days))
    return new Date(t).toLocaleDateString(root.locale, Locale.ShortFormat)
  }

  function checkGlyph(state) {
    if (state === "success") return "\u{F05E0}"
    if (state === "failure") return "\u{F0159}"
    if (state === "pending") return "\u{F0150}"
    return "\u{F04C2}"
  }

  function checkColor(state) {
    if (state === "success") return Commons.Color.accent
    if (state === "failure") return Commons.Color.urgent
    if (state === "pending") return Commons.Color.warning
    return Commons.Color.muted
  }

  function parseDate(s) {
    var p = String(s).split("-")
    return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]))
  }

  // Month name above the first week that holds the 1st of a month.
  function monthLabel(index) {
    var w = root.weeks[index]
    if (!w || w.length === 0) return ""
    for (var i = 0; i < w.length; i++) {
      var d = parseDate(w[i].date)
      if (d.getDate() === 1 || (index === 0 && i === 0 && d.getDate() <= 7))
        return root.locale.monthName(d.getMonth(), Locale.ShortFormat)
    }
    return ""
  }

  Component.onCompleted: refresh()

  Timer {
    interval: root.refreshSec * 1000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: fetcher
    command: [root.fetcherPath]
    stdout: StdioCollector {
      onStreamFinished: {
        var data = null
        try { data = JSON.parse(text) } catch (e) { data = null }
        if (!data) { root.errorKey = "http"; return }
        if (data.ok) { root.snapshot = data; root.errorKey = "" }
        else {
          var known = ["noauth", "unauthorized", "offline", "http"]
          root.errorKey = known.indexOf(data.error) >= 0 ? data.error : "http"
          // Keep the last good chart when only the network failed.
          if (data.error !== "offline") root.snapshot = null
        }
      }
    }
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰊤"
    slotSize: Style.bar.statusSlot
    tooltipText: root.popupOpen ? "" : (root.ready && root.snapshot.reviewCount > 0
      ? strings.tn("tooltip.reviews", root.snapshot.reviewCount).arg(Commons.I18n.formatNumber(root.snapshot.reviewCount))
      : strings.t("tooltip"))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) root.refresh()
      else if (mouseButton === Qt.RightButton) {
        if (root.ready && /^[A-Za-z0-9-]+$/.test(root.snapshot.login))
          Quickshell.execDetached(["xdg-open", "https://github.com/" + root.snapshot.login])
        else Quickshell.execDetached(["xdg-open", "https://github.com"])
      } else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.refresh()
      }
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  // A small rounded tag: Draft, Approved, Changes requested.
  component Badge: Rectangle {
    property string label
    property color tint: Commons.Color.muted
    visible: label !== ""
    width: badgeText.implicitWidth + Style.space(10)
    height: badgeText.implicitHeight + Style.space(2)
    radius: height / 2
    color: Qt.rgba(tint.r, tint.g, tint.b, 0.16)
    border.width: 1
    border.color: Qt.rgba(tint.r, tint.g, tint.b, 0.5)
    Label {
      id: badgeText
      anchors.centerIn: parent
      text: parent.label
      color: parent.tint
      font.pixelSize: Style.font.caption
    }
  }

  // One pull request: check status, title, and repo#number · author · age.
  component PrRow: Rectangle {
    id: prRow
    property var pr: ({})
    property bool showAuthor: false
    readonly property string badgeLabel: pr.draft ? strings.t("pr.draft")
      : pr.review === "approved" ? strings.t("pr.approved")
      : pr.review === "changes" ? strings.t("pr.changes") : ""
    readonly property color badgeTint: pr.draft ? Commons.Color.muted
      : pr.review === "approved" ? Commons.Color.accent : Commons.Color.urgent

    width: parent ? parent.width : 0
    height: rowContent.implicitHeight + Style.space(10)
    radius: Style.space(6)
    color: rowHover.hovered
      ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
      : "transparent"
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: root.openUrl(prRow.pr.url) }

    Label {
      id: mark
      x: Style.space(6)
      y: Style.space(5) + (titleText.implicitHeight - implicitHeight) / 2
      text: root.checkGlyph(prRow.pr.checks)
      color: root.checkColor(prRow.pr.checks)
      opacity: prRow.pr.draft ? 0.6 : 1
    }

    Column {
      id: rowContent
      x: mark.x + mark.implicitWidth + Style.space(8)
      y: Style.space(5)
      width: prRow.width - x - Style.space(6)
      spacing: Style.space(2)

      Label {
        id: titleText
        width: parent.width
        elide: Text.ElideRight
        text: prRow.pr.title
        opacity: prRow.pr.draft ? 0.7 : 1
      }

      Item {
        width: parent.width
        height: Math.max(meta.implicitHeight, badge.height)
        Label {
          id: meta
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - (badge.visible ? badge.width + Style.space(8) : 0)
          elide: Text.ElideMiddle
          font.pixelSize: Style.font.caption
          opacity: 0.6
          text: {
            var parts = [prRow.pr.repo + " #" + prRow.pr.number]
            if (prRow.showAuthor && prRow.pr.author) parts.push(prRow.pr.author)
            var age = root.ago(prRow.pr.updated)
            if (age) parts.push(age)
            return parts.join("  ·  ")
          }
        }
        Badge {
          id: badge
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          label: prRow.badgeLabel
          tint: prRow.badgeTint
        }
      }
    }
  }

  // A titled list of pull requests with its total and a link to the rest.
  component PrList: Column {
    id: prList
    property string title
    property int total: 0
    property var items: []
    property bool showAuthor: false
    property string emptyText
    property real maxListHeight: Style.space(300)
    spacing: Style.space(2)

    Row {
      spacing: Style.space(8)
      bottomPadding: Style.space(4)
      Label { text: prList.title; font.bold: true }
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: countText.implicitWidth + Style.space(12)
        height: countText.implicitHeight + Style.space(2)
        radius: height / 2
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, prList.total > 0 ? 0.22 : 0.08)
        Label {
          id: countText
          anchors.centerIn: parent
          text: Commons.I18n.formatNumber(prList.total)
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    Label {
      visible: prList.items.length === 0
      leftPadding: Style.space(6)
      topPadding: Style.space(4)
      text: prList.emptyText
      opacity: 0.55
    }

    // Up to six rows tall; the rest scroll. Both lists share the height so
    // the popup doesn't change size as they fill.
    Item {
      visible: prList.items.length > 0
      width: parent.width
      height: Math.min(listView.contentHeight, prList.maxListHeight)

      ListView {
        id: listView
        anchors.fill: parent
        clip: true
        model: prList.items
        boundsBehavior: Flickable.StopAtBounds
        delegate: PrRow { pr: modelData; showAuthor: prList.showAuthor; width: listView.width - scrollTrack.width - Style.space(4) }
      }

      WheelScroll { flickable: listView; stepHeight: Style.space(24) }

      // Thin scroll bar, only when there is more than fits.
      Rectangle {
        id: scrollTrack
        visible: listView.contentHeight > listView.height + 1
        anchors.right: parent.right
        width: visible ? Style.space(3) : 0
        height: parent.height
        radius: width / 2
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
        Rectangle {
          width: parent.width
          radius: width / 2
          y: listView.visibleArea.yPosition * parent.height
          height: Math.max(Style.space(16), listView.visibleArea.heightRatio * parent.height)
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.35)
        }
      }
    }
  }

  component Stat: Column {
    property string title
    property string value
    spacing: Style.space(2)
    Label { text: parent.title; opacity: 0.65; font.pixelSize: Style.font.caption }
    Label { text: parent.value; font.pixelSize: Style.font.subtitle; font.bold: true }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    // contentWidth is the whole card, padding and border included.
    contentWidth: popup.fittedContentWidth(Math.max(Style.space(320), root.chartWidth) + popup.padding * 2 + Style.space(4))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Row {
        spacing: Style.space(8)
        Label {
          text: root.ready ? root.snapshot.login : "GitHub"
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Label {
          anchors.baseline: parent.children[0].baseline
          visible: root.ready
          opacity: 0.65
          text: root.ready ? strings.tn("contributions", root.snapshot.total).arg(Commons.I18n.formatNumber(root.snapshot.total)) : ""
        }
      }

      Label {
        visible: !root.ready
        width: parent.width
        wrapMode: Text.Wrap
        opacity: 0.8
        text: root.errorKey !== "" ? strings.t("error." + root.errorKey) : strings.t("loading")
      }

      // The calendar: one column per week, Sunday at the top.
      Item {
        visible: root.ready
        width: root.gutter + root.weeks.length * root.step
        height: monthRow.height + Style.space(4) + 7 * root.step

        Repeater {
          model: [1, 3, 5]
          Label {
            x: 0
            y: monthRow.height + Style.space(4) + modelData * root.step + (root.cell - height) / 2
            text: root.locale.dayName(modelData, Locale.ShortFormat)
            font.pixelSize: Style.font.caption
            opacity: 0.6
          }
        }

        Item {
          id: monthRow
          x: root.gutter
          width: parent.width - root.gutter
          height: monthMetrics.height
          Label { id: monthMetrics; text: "M"; visible: false; font.pixelSize: Style.font.caption }
          Repeater {
            model: root.weeks.length
            Label {
              x: index * root.step
              text: root.monthLabel(index)
              font.pixelSize: Style.font.caption
              opacity: 0.6
            }
          }
        }

        Repeater {
          model: root.weeks
          Item {
            id: weekCol
            readonly property var week: modelData
            readonly property int weekIndex: index
            x: root.gutter + weekIndex * root.step
            y: monthRow.height + Style.space(4)
            Repeater {
              model: weekCol.week
              Rectangle {
                y: modelData.weekday * root.step
                width: root.cell
                height: root.cell
                radius: Math.max(2, root.cell * 0.22)
                color: root.levelColor(modelData.level)
                border.width: root.hoveredDay === modelData ? 1 : 0
                border.color: Commons.Color.popups.text
                HoverHandler {
                  onHoveredChanged: {
                    if (hovered) root.hoveredDay = modelData
                    else if (root.hoveredDay === modelData) root.hoveredDay = null
                  }
                }
              }
            }
          }
        }
      }

      // Hovered day on the left, legend on the right.
      Item {
        visible: root.ready
        width: parent.width
        height: legend.height
        Label {
          anchors.verticalCenter: parent.verticalCenter
          font.pixelSize: Style.font.caption
          opacity: 0.75
          text: root.hoveredDay
            ? strings.tn("day", root.hoveredDay.count)
                .arg(Commons.I18n.formatNumber(root.hoveredDay.count))
                .arg(root.parseDate(root.hoveredDay.date).toLocaleDateString(root.locale, Locale.LongFormat))
            : ""
        }
        Row {
          id: legend
          anchors.right: parent.right
          spacing: Style.space(3)
          Label { text: strings.t("less"); font.pixelSize: Style.font.caption; opacity: 0.6; anchors.verticalCenter: parent.verticalCenter }
          Repeater {
            model: 5
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: root.cell; height: root.cell
              radius: Math.max(2, root.cell * 0.22)
              color: root.levelColor(index)
            }
          }
          Label { text: strings.t("more"); font.pixelSize: Style.font.caption; opacity: 0.6; anchors.verticalCenter: parent.verticalCenter }
        }
      }

      Row {
        visible: root.ready
        spacing: Style.space(28)
        Stat { title: strings.t("today"); value: root.ready ? Commons.I18n.formatNumber(root.snapshot.today) : "" }
        Stat { title: strings.t("week"); value: root.ready ? Commons.I18n.formatNumber(root.snapshot.week) : "" }
        Stat { title: strings.t("streak"); value: root.ready ? strings.tn("days", root.snapshot.streak).arg(Commons.I18n.formatNumber(root.snapshot.streak)) : "" }
        Stat { title: strings.t("longest"); value: root.ready ? strings.tn("days", root.snapshot.longest).arg(Commons.I18n.formatNumber(root.snapshot.longest)) : "" }
      }

      Rectangle {
        visible: root.ready
        width: parent.width
        height: 1
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1)
      }

      // Waiting for your review first: that's someone else waiting on you.
      Row {
        id: prColumns
        visible: root.ready
        width: parent.width
        spacing: Style.space(24)
        readonly property real columnWidth: (width - spacing) / 2

        PrList {
          width: prColumns.columnWidth
          title: strings.t("pr.reviews")
          total: root.ready ? root.snapshot.reviewCount || 0 : 0
          items: root.ready && Array.isArray(root.snapshot.reviews) ? root.snapshot.reviews : []
          showAuthor: true
          emptyText: strings.t("pr.reviewsEmpty")
        }

        PrList {
          width: prColumns.columnWidth
          title: strings.t("pr.mine")
          total: root.ready ? root.snapshot.myPrCount || 0 : 0
          items: root.ready && Array.isArray(root.snapshot.myPrs) ? root.snapshot.myPrs : []
          emptyText: strings.t("pr.mineEmpty")
        }
      }
    }
  }
}

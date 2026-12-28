// SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
#include "DisplayArrangement.h"

#include <QCoreApplication>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QRegularExpression>
#include <QSaveFile>
#include <algorithm>
#include <csignal>

namespace {
QString label(const char *english, const char *korean)
{
  const auto translated = QCoreApplication::translate("ServerConfigDialog", "Computers");
  return QString::fromUtf8(translated == QStringLiteral("컴퓨터") ? korean : english);
}
} // namespace

DisplayArrangement::DisplayArrangement(const QString &directory, QWidget *parent)
    : QWidget(parent),
      m_directory(directory)
{
  setObjectName("displayArrangement");
  setFocusPolicy(Qt::StrongFocus);
  setMinimumSize(510, 340);
  setAccessibleName(label("Display arrangement", "디스플레이 배치"));
  QDir().mkpath(directory);
  m_watcher.addPath(directory);
  connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &DisplayArrangement::reload);
  reload();
}

void DisplayArrangement::reload()
{
  QFile file(m_directory + "/current.json");
  QJsonObject data;
  if (file.open(QIODevice::ReadOnly))
    data = QJsonDocument::fromJson(file.readAll()).object();
  const auto pid = data.value("pid").toInt();
  const auto key = data.value("profile").toString();
  const auto map = data.value("map").toObject();
  static const QRegularExpression profile("^[a-f0-9]{64}\\.json$");
  const bool live = pid > 0 && ::kill(pid, 0) == 0 && profile.match(key).hasMatch();
  const QPoint saved(map.value("x").toInt(), map.value("y").toInt());
  const auto snapshot = QJsonDocument(data).toJson(QJsonDocument::Compact);
  if (live && snapshot == m_snapshot)
    return;
  m_panels.clear();
  m_snapshot = snapshot;
  m_selected = -1;
  m_drag = false;
  unsetCursor();
  m_profile = live ? key : QString();
  m_base = saved;
  const auto positions = map.value("positions").toObject();
  if (live) {
    for (bool client : {false, true}) {
      const auto screens = map.value(client ? "client" : "server").toArray();
      for (const auto &item : screens) {
        const auto p = item.toObject();
        QRect r(p.value("x").toInt(), p.value("y").toInt(), p.value("w").toInt(), p.value("h").toInt());
        if (!r.isValid())
          continue;
        const auto id = p.value("id").toString();
        if (client) {
          if (m_selected < 0)
            m_selected = m_panels.size();
          const auto position = positions.value(id).toObject();
          if (position.isEmpty())
            r.translate(saved);
          else
            r.moveTopLeft({position.value("x").toInt(), position.value("y").toInt()});
        }
        m_panels.append({r, p.value("name").toString(), client, id, r.topLeft()});
      }
    }
  }
  update();
  Q_EMIT changed();
}

void DisplayArrangement::setComputerNames(const QString &server, const QString &client)
{
  m_serverName = server;
  m_clientName = client;
  update();
}

bool DisplayArrangement::modified() const
{
  return std::ranges::any_of(m_panels, [](const Panel &p) { return p.saved != p.rect.topLeft(); });
}

static bool touches(QRectF a, QRectF b)
{
  const auto width = std::min(a.right(), b.right()) - std::max(a.left(), b.left());
  const auto height = std::min(a.bottom(), b.bottom()) - std::max(a.top(), b.top());
  return (width == 0 && height > 0) || (height == 0 && width > 0);
}

bool DisplayArrangement::connected() const
{
  QList<QRect> reached, remaining;
  for (const auto &panel : m_panels)
    (panel.client ? remaining : reached).append(panel.rect);
  while (!remaining.isEmpty()) {
    const auto next = std::ranges::find_if(remaining, [&](const QRect &display) {
      return std::ranges::any_of(reached, [&](const QRect &other) { return touches(display, other); });
    });
    if (next == remaining.end())
      return false;
    reached.append(*next);
    remaining.erase(next);
  }
  return true;
}

void DisplayArrangement::reset()
{
  for (auto &p : m_panels)
    p.rect.moveTopLeft(p.saved);
  update();
  Q_EMIT changed();
}

bool DisplayArrangement::save()
{
  if (!modified())
    return true;
  if (m_profile.isEmpty() || !connected())
    return false;
  QJsonObject positions;
  for (const auto &p : m_panels)
    if (p.client)
      positions.insert(p.id, QJsonObject{{"x", p.rect.x()}, {"y", p.rect.y()}});
  QSaveFile file(m_directory + "/" + m_profile);
  const auto bytes =
      QJsonDocument(QJsonObject{{"x", m_base.x()}, {"y", m_base.y()}, {"positions", positions}}).toJson();
  if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
    return false;
  for (auto &p : m_panels)
    p.saved = p.rect.topLeft();
  return true;
}

QTransform DisplayArrangement::projection() const
{
  if (m_drag)
    return m_projection;
  QRect bounds;
  for (const auto &panel : m_panels)
    bounds |= panel.rect;
  const auto area = rect().adjusted(34, 72, -34, -60);
  const auto scale = std::min(qreal(area.width()) / bounds.width(), qreal(area.height()) / bounds.height());
  QTransform transform;
  transform.translate(area.center().x(), area.center().y());
  transform.scale(scale, scale);
  transform.translate(-bounds.center().x(), -bounds.center().y());
  return transform;
}

// Snap just the selected display. Try alignment with every other edge
// as well as the closest point, so a screen can fit into an inside corner.
QPoint DisplayArrangement::snap(QPoint proposed) const
{
  const auto &moving = m_panels.at(m_selected);
  QPoint result = moving.rect.topLeft();
  qreal minimum = std::numeric_limits<qreal>::max();
  const auto consider = [&](QPoint candidate, bool aligned) {
    const auto distance = QLineF(candidate, proposed).length() - (aligned && m_drag ? 6 / m_projection.m11() : 0);
    if (distance >= minimum)
      return;
    const QRect rect(candidate, moving.rect.size());
    for (const auto &p : m_panels)
      if (&p != &moving && p.rect.intersects(rect))
        return;
    result = candidate;
    minimum = distance;
  };
  for (const auto &other : m_panels) {
    if (&other == &moving)
      continue;
    for (bool vertical : {false, true}) {
      const int span = vertical ? moving.rect.height() : moving.rect.width();
      const int depth = vertical ? moving.rect.width() : moving.rect.height();
      const int start = vertical ? other.rect.top() : other.rect.left();
      const int end = start + (vertical ? other.rect.height() : other.rect.width());
      const int normal = vertical ? other.rect.left() : other.rect.top();
      const int far = normal + (vertical ? other.rect.width() : other.rect.height());
      const int gap = std::min({48, span, end - start});
      const auto point = [&](int along, int across) {
        return vertical ? QPoint(across, along) : QPoint(along, across);
      };
      for (int across : {normal - depth, far}) {
        const int along = std::clamp(vertical ? proposed.y() : proposed.x(), start + gap - span, end - gap);
        consider(point(along, across), false);
        for (int align : {start, start + (end - start - span) / 2, end - span})
          consider(point(align, across), true);
        for (const auto &neighbor : m_panels) {
          if (&neighbor == &moving || &neighbor == &other)
            continue;
          const auto r = neighbor.rect;
          for (int align : {vertical ? r.y() - span : r.x() - span, vertical ? r.bottom() + 1 : r.right() + 1})
            if (start + gap - span <= align && align <= end - gap)
              consider(point(align, across), true);
        }
      }
    }
  }
  return result;
}

void DisplayArrangement::moveDisplay(QPoint origin)
{
  if (m_selected < 0 || m_panels.at(m_selected).rect.topLeft() == origin)
    return;
  m_panels[m_selected].rect.moveTopLeft(origin);
  update();
  Q_EMIT changed();
}

void DisplayArrangement::mousePressEvent(QMouseEvent *event)
{
  if (!available() || event->button() != Qt::LeftButton)
    return;
  m_projection = projection();
  for (int i = 0; i < m_panels.size(); ++i) {
    const auto &panel = m_panels.at(i);
    if (panel.client && m_projection.mapRect(panel.rect).contains(event->pos())) {
      m_selected = i;
      m_drag = true;
      m_initial = panel.rect.topLeft();
      m_press = event->position();
      setCursor(Qt::ClosedHandCursor);
      update();
      break;
    }
  }
}

void DisplayArrangement::mouseMoveEvent(QMouseEvent *event)
{
  if (m_drag) {
    const auto delta = (event->position() - m_press) / m_projection.m11();
    moveDisplay(snap(m_initial + delta.toPoint()));
  }
}

void DisplayArrangement::mouseReleaseEvent(QMouseEvent *event)
{
  if (event->button() != Qt::LeftButton || !m_drag)
    return;
  if ((event->position() - m_press).manhattanLength() > 3)
    mouseMoveEvent(event);
  m_drag = false;
  unsetCursor();
  update();
}

void DisplayArrangement::keyPressEvent(QKeyEvent *event)
{
  if (m_selected < 0)
    return QWidget::keyPressEvent(event);
  const int step = event->modifiers().testFlag(Qt::ShiftModifier) ? 100 : 10;
  QPoint delta;
  switch (event->key()) {
  case Qt::Key_Left:
    delta.setX(-step);
    break;
  case Qt::Key_Right:
    delta.setX(step);
    break;
  case Qt::Key_Up:
    delta.setY(-step);
    break;
  case Qt::Key_Down:
    delta.setY(step);
    break;
  default:
    return QWidget::keyPressEvent(event);
  }
  moveDisplay(snap(m_panels.at(m_selected).rect.topLeft() + delta));
}

void DisplayArrangement::paintEvent(QPaintEvent *)
{
  QPainter painter(this);
  painter.setRenderHint(QPainter::Antialiasing);
  painter.setPen(palette().color(QPalette::WindowText));
  if (!available()) {
    painter.drawText(
        rect(), Qt::AlignCenter,
        label(
            "Connect both Macs via Thunderbolt to arrange displays.",
            "두 Mac이 Thunderbolt로 연결되면 디스플레이를 배치할 수 있습니다."
        )
    );
    return;
  }
  const auto hint = label(
      "Drag each client display. Move the pointer or a window across a green edge.",
      "클라이언트 화면을 하나씩 드래그하세요. 초록색 경계로 커서와 창을 옮길 수 있습니다."
  );
  painter.drawText(rect().adjusted(0, 12, 0, 0), Qt::AlignHCenter | Qt::AlignTop, hint);
  painter.drawText(
      rect().adjusted(0, 0, 0, -14), Qt::AlignHCenter | Qt::AlignBottom,
      connected() ? label(
                        "This layout applies only to Deskflow. macOS keeps its display arrangement.",
                        "이 배치는 Deskflow에만 적용됩니다. macOS 디스플레이 배치는 유지됩니다."
                    )
                  : label(
                        "Connect every screen to the layout before saving.",
                        "모든 화면의 가장자리가 서로 이어지도록 배치해 주세요."
                    )
  );
  const auto transform = projection();
  painter.setClipRect(rect().adjusted(0, 45, 0, -43));
  int clientCount = 0, serverCount = 0;
  for (const auto &panel : m_panels) {
    const auto r = transform.mapRect(QRectF(panel.rect)).adjusted(2, 2, -2, -2);
    const auto number = panel.client ? ++clientCount : ++serverCount;
    QLinearGradient fill(r.topLeft(), r.bottomRight());
    fill.setColorAt(0, panel.client ? QColor("#196E84") : QColor("#2662AE"));
    fill.setColorAt(1, panel.client ? QColor("#104659") : QColor("#203E78"));
    const bool selected = hasFocus() && m_selected >= 0 && &m_panels.at(m_selected) == &panel;
    painter.setPen(selected ? QPen(palette().highlight(), 3) : QPen(Qt::NoPen));
    painter.setBrush(fill);
    painter.drawRoundedRect(r, 7, 7);
    painter.save();
    painter.setClipRect(r, Qt::IntersectClip);
    painter.setPen(Qt::white);
    QFont title = font();
    title.setBold(true);
    painter.setFont(title);
    const auto role = panel.client ? label("Client", "클라이언트") : label("Server", "서버");
    const auto machine = panel.client ? m_clientName : m_serverName;
    const auto caption = machine.isEmpty() ? role : role + " · " + machine;
    const bool details = r.height() > 65;
    painter.drawText(
        r.translated(0, details ? -18 : 0), Qt::AlignCenter,
        painter.fontMetrics().elidedText(caption, Qt::ElideRight, int(r.width()) - 6)
    );
    painter.setFont(font());
    if (details) {
      painter.drawText(
          r, Qt::AlignCenter,
          painter.fontMetrics().elidedText(
              QString("%1 · %2").arg(number).arg(panel.name), Qt::ElideMiddle, int(r.width()) - 12
          )
      );
      painter.drawText(
          r.translated(0, 18), Qt::AlignCenter, QString("%1 × %2").arg(panel.rect.width()).arg(panel.rect.height())
      );
    }
    painter.restore();
  }
  painter.setPen(QPen(QColor("#26CD77"), 5, Qt::SolidLine, Qt::RoundCap));
  for (const auto &a : m_panels) {
    for (const auto &b : m_panels) {
      if (a.client || !b.client)
        continue;
      const QRectF s(a.rect), c(b.rect);
      const auto left = std::max(s.left(), c.left()), right = std::min(s.right(), c.right());
      const auto top = std::max(s.top(), c.top()), bottom = std::min(s.bottom(), c.bottom());
      if ((top == bottom && left < right) || (left == right && top < bottom))
        painter.drawLine(transform.map(QPointF(left, top)), transform.map(QPointF(right, bottom)));
    }
  }
}

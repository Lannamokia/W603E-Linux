// SPDX-License-Identifier: GPL-2.0-or-later
// W603E / Plasma 6.3: mirror without inventing timings for the fixed eDP panel.
#pragma once
#include <KScreen/Config>
#include <KScreen/Mode>
#include <KScreen/Output>
#include <KScreen/SetConfigOperation>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QGuiApplication>
#include <QFile>
#include <QSettings>
#include <QStandardPaths>
#include <cmath>

namespace W603E {
using namespace KScreen;
inline QString statePath()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + QStringLiteral("/w603e/kscreen-mirror.ini");
}
inline bool supported(const OutputPtr &panel, const OutputPtr &hdmi)
{
    return QGuiApplication::platformName().startsWith("wayland") && panel->name() == "eDP-1" && hdmi->name() == "HDMI-A-1"
        && panel->currentMode() && panel->currentMode()->size() == QSize(1920,1200) && hdmi->currentMode()
        && panel->rotation() == Output::None && hdmi->rotation() == Output::None;
}
inline void notify(const QString &message)
{
    qWarning().noquote() << "W603E mirror:" << message;
    auto msg = QDBusMessage::createMethodCall("org.kde.plasmashell", "/org/kde/osdService", "org.kde.osdService", "showText");
    msg << QStringLiteral("video-display") << message;
    QDBusConnection::sessionBus().send(msg);
}
inline bool active(const OutputPtr &panel, const OutputPtr &hdmi, const QSettings &s)
{
    return panel->isEnabled() && hdmi->isEnabled() && panel->pos() == hdmi->pos()
        && s.value("display").toString() == hdmi->hash()
        && s.value("mirrorSize").toSize() == hdmi->currentMode()->size()
        && qFuzzyCompare(s.value("hdmiMirror").toDouble(), hdmi->scale())
        && qFuzzyCompare(s.value("panelMirror").toDouble(), panel->scale());
}
// Use only advertised 16:10 timings. KWin quantizes scale to units of 1/120;
// both outputs must cover exactly the same integer logical rectangle.
inline SetConfigOperation *mirror(const ConfigPtr &copy, const OutputPtr &panel, const OutputPtr &hdmi)
{
    if (!supported(panel, hdmi)) return nullptr;
    const QSize pixels = panel->currentMode()->size();
    ModePtr best;
    for (const auto &m : hdmi->modes()) {
        const QSize size = m->size();
        if (size.width() * 10 != size.height() * 16 || size.width() < 1280 || size.width() > 1920
            || std::abs(m->refreshRate()-60) > 1) continue;
        if (!best || size.width() > best->size().width() || (size == best->size() && m->refreshRate() > best->refreshRate())) best = m;
    }
    if (!best) {
        notify(QStringLiteral("外屏没有可用的 16:10 模式，已保留原布局"));
        return nullptr;
    }
    int ticks = 0;
    for (int n = 120; n <= 300; ++n) {
        if ((pixels.width()*120) % n || (pixels.height()*120) % n || (n*best->size().width()) % pixels.width()) continue;
        if (!ticks || std::abs(n - panel->scale()*120) < std::abs(ticks - panel->scale()*120)) ticks = n;
    }
    if (!ticks) {
        notify(QStringLiteral("两屏无法匹配相同的桌面尺寸，已保留原布局"));
        return nullptr;
    }
    const double scale = ticks / 120.0;
    const double externalScale = scale * best->size().width() / pixels.width();
    QSettings s(statePath(), QSettings::IniFormat);
    if (!active(panel,hdmi,s)) {
        // Mode IDs are ephemeral. Save dimensions and exact refresh rate instead.
        s.setValue("display", hdmi->hash());
        s.setValue("panelScale", panel->scale());
        s.setValue("hdmiScale", hdmi->scale());
        s.setValue("hdmiSize", hdmi->currentMode()->size());
        s.setValue("hdmiHz", hdmi->currentMode()->refreshRate());
        s.setValue("mirrorSize", best->size());
        s.setValue("panelMirror", scale);
        s.setValue("hdmiMirror", externalScale);
        s.sync();
        if (s.status() != QSettings::NoError) {
            notify(QStringLiteral("无法保存当前显示设置，已取消复制"));
            return nullptr;
        }
    }
    panel->setEnabled(true);
    hdmi->setEnabled(true);
    panel->setPos(QPoint());
    hdmi->setPos(QPoint());
    hdmi->setCurrentModeId(best->id());
    panel->setScale(scale);
    hdmi->setScale(externalScale);
    qInfo() << "W603E mirror:" << pixels << scale << best->size() << externalScale << "logical" << pixels / scale;
    auto *job = new SetConfigOperation(copy);
    QObject::connect(job, &ConfigOperation::finished, job, [](ConfigOperation *op) {
        if (op->hasError()) notify(QStringLiteral("复制显示失败：") + op->errorString());
    });
    return job;
}
inline bool restore(const OutputPtr &panel, const OutputPtr &hdmi)
{
    if (!supported(panel,hdmi)) return false;
    QSettings s(statePath(), QSettings::IniFormat);
    if (!active(panel,hdmi,s)) return false;
    const double a = s.value("panelScale").toDouble(), b = s.value("hdmiScale").toDouble();
    if (!(a >= 0.5 && a <= 5 && b >= 0.5 && b <= 5)) return false;
    for (const auto &m : hdmi->modes()) {
        if (m->size() == s.value("hdmiSize").toSize() && std::abs(m->refreshRate() - s.value("hdmiHz").toDouble()) < 0.005) {
            hdmi->setCurrentModeId(m->id());
            panel->setScale(a);
            hdmi->setScale(b);
            qInfo() << "W603E mirror: restoring" << a << m->size() << b;
            return true;
        }
    }
    return false;
}
// KWin 6.3 remembers the scale per output, including after an unplug. The
// existing tray applet already gets topology notifications; no polling service.
inline void undock(const ConfigPtr &config)
{
    const auto copy = config->clone();
    const auto outputs = copy->connectedOutputs();
    if (outputs.size() != 1) return;
    const auto panel = outputs.first();
    if (panel->name() != "eDP-1" || !panel->isEnabled()) return;
    QSettings s(statePath(), QSettings::IniFormat);
    const double scale = s.value("panelScale").toDouble();
    if (scale >= 0.5 && scale <= 5 && qFuzzyCompare(panel->scale(), s.value("panelMirror").toDouble())
        && !qFuzzyCompare(panel->scale(), scale)) {
        panel->setScale(scale);
        new SetConfigOperation(copy);
    }
}
} // namespace W603E

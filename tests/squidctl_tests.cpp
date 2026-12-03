#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"

class SquidCtlTests : public QObject {
    Q_OBJECT

private slots:
    void defaultsMatchDailyDriverInkblot()
    {
        QTemporaryDir dir;
        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);

        QCOMPARE(backend.model(), QString("inkblot"));
        QCOMPARE(backend.activePreset(), QString("daily"));
        QCOMPARE(backend.ctx(), 131072);
        QCOMPARE(backend.maxOut(), 65536);
        QCOMPARE(backend.basin(), true);
        QCOMPARE(backend.localKv(), QString("wht_q4"));
        QCOMPARE(backend.effectiveN2(), 96);
        QCOMPARE(backend.fast(), true);
        QCOMPARE(backend.mtp(), 7);
        QCOMPARE(backend.demote(), 300);
        QCOMPARE(backend.prefixCacheRamMb(), 4096);
        QCOMPARE(backend.prefixCacheDiskMb(), 16384);
        QCOMPARE(backend.httpRecvTimeoutS(), 10);
        QCOMPARE(backend.httpSendTimeoutS(), 30);
        QCOMPARE(backend.dirty(), false);
    }

    void presetSwitchingAndCustomDetection()
    {
        QTemporaryDir dir;
        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        backend.setModel("caveling");

        backend.applyPreset("long_session");
        QCOMPARE(backend.model(), QString("caveling")); // Model stays intact across preset switch.
        QCOMPARE(backend.activePreset(), QString("long_session"));
        QCOMPARE(backend.ctx(), 262144);
        QCOMPARE(backend.basin(), true);
        QCOMPARE(backend.effectiveN2(), 80);

        backend.applyPreset("dense");
        QCOMPARE(backend.activePreset(), QString("dense"));
        QCOMPARE(backend.basin(), false);
        QCOMPARE(backend.kv(), QString("wht_q4"));
        QCOMPARE(backend.effectiveN2(), 0);

        backend.applyPreset("zero_loss");
        QCOMPARE(backend.activePreset(), QString("zero_loss"));
        QCOMPARE(backend.basin(), true);
        QCOMPARE(backend.localKv(), QString("bf16"));
        QCOMPARE(backend.effectiveN2(), 64);

        // Tweaking a variable drops into custom.
        backend.setN2Value(110);
        QCOMPARE(backend.activePreset(), QString("custom"));
    }

    void saveAndReloadRoundTrip()
    {
        QTemporaryDir dir;
        const QString envPath = dir.filePath("config/env");

        {
            Backend backend(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
            backend.setModel("caveling");
            backend.setUncensor(false);
            backend.setMaxOut(32768);
            backend.applyPreset("long_session");
            backend.setBasinResident(3000); // rounds up to multiple of 256 -> 3072 (matches basin_kv.zig)
            backend.setBasinCap(6);
            backend.setBasinAlpha(0.35);
            backend.setBasinCofetch(false);
            backend.setDsparkRing(8192);
            backend.setDraftVocab("full");
            backend.setPrefixStore(false);
            backend.setPrefixCacheRamMb(2048);
            backend.setPrefixCacheDiskMb(8192);
            backend.setVision(false);
            backend.setImageMaxTokens(1024);
            backend.setHttpRecvTimeoutS(25);
            backend.setHttpSendTimeoutS(60);
            backend.setPort(8090);
            QVERIFY(backend.dirty());
            QVERIFY(backend.save());
            QVERIFY(!backend.dirty());
        }

        Backend reloaded(envPath, dir.path(), dir.filePath("squid.log"), {}, false);
        QCOMPARE(reloaded.model(), QString("caveling"));
        QCOMPARE(reloaded.uncensor(), false);
        QCOMPARE(reloaded.ctx(), 262144);
        QCOMPARE(reloaded.maxOut(), 32768);
        QCOMPARE(reloaded.basin(), true);
        QCOMPARE(reloaded.n2Auto(), false);
        QCOMPARE(reloaded.n2Value(), 80);
        QCOMPARE(reloaded.basinResident(), 3072);
        QCOMPARE(reloaded.basinCap(), 6);
        QVERIFY(qAbs(reloaded.basinAlpha() - 0.35) < 0.001);
        QCOMPARE(reloaded.basinCofetch(), false);
        QCOMPARE(reloaded.dsparkRing(), 8192);
        QCOMPARE(reloaded.draftVocab(), QString("full"));
        QCOMPARE(reloaded.prefixStore(), false);
        QCOMPARE(reloaded.prefixCacheRamMb(), 2048);
        QCOMPARE(reloaded.prefixCacheDiskMb(), 8192);
        QCOMPARE(reloaded.vision(), false);
        QCOMPARE(reloaded.imageMaxTokens(), 1024);
        QCOMPARE(reloaded.httpRecvTimeoutS(), 25);
        QCOMPARE(reloaded.httpSendTimeoutS(), 60);
        QCOMPARE(reloaded.port(), 8090);
        QVERIFY(reloaded.commandPreview().contains("MAX_OUT=32768"));
        QVERIFY(reloaded.commandPreview().contains("SQUID_HTTP_RECV_TIMEOUT_S=25"));
        QVERIFY(reloaded.commandPreview().contains("SQUID_HTTP_SEND_TIMEOUT_S=60"));
        QVERIFY(!reloaded.dirty());
    }

    void discoversLocalCheckpointsAndPriors()
    {
        QTemporaryDir dir;
        QDir root(dir.path());
        root.mkpath("inkblot-2-mini-uncensored-squid");
        write(dir.filePath("inkblot-2-mini-uncensored-squid/uncensor.safetensors"), "x");
        root.mkpath("custom-test-model");
        write(dir.filePath("custom-test-model/config.json"), "{}");
        write(dir.filePath("inkblot-2-mini-routing-prior.bin"), "prior");

        Backend backend(dir.filePath("env"), dir.path(), dir.filePath("squid.log"), {}, false);
        QCOMPARE(backend.models().size(), 2);
        QVERIFY(backend.currentModelHasUncensor());
        QCOMPARE(backend.priors().size(), 2); // auto + inkblot-2-mini-routing-prior.bin
    }

    void themeFallsBackAndReadsAccent()
    {
        QTemporaryDir dir;
        Theme fallback(dir.path());
        QCOMPARE(fallback.accent(), QString("#FFD60A"));
        QCOMPARE(fallback.accentForeground(), QString("black"));

        QDir(dir.path()).mkpath("theme");
        write(dir.filePath("theme/colors.toml"), "accent = \"#112233\"\n");
        Theme themed(dir.path());
        QCOMPARE(themed.accent(), QString("#112233"));
        QCOMPARE(themed.accentForeground(), QString("white"));
    }

    void themeFollowsHyprlandRounding()
    {
        QTemporaryDir dir;
        const QString response = dir.filePath("response.json");
        const QString command = dir.filePath("hyprctl");
        write(command, "#!/bin/sh\ncat '" + response.toUtf8() + "'\n");
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        write(response, "{\"int\":0}");

        Theme theme(dir.path(), nullptr, command);
        QCOMPARE(theme.radius(), 0);
        write(response, "{\"int\":8}");
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFollowsLanguageFile()
    {
        QTemporaryDir dir;
        write(dir.filePath("language"), "da\n");
        write(dir.filePath("da.json"), R"({"Save": "Gem"})");

        Translator translator(dir.filePath("language"), dir.path());
        QCOMPARE(translator.language(), QString("da"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Gem"));
        QVERIFY(translator.translate("Main", "Unknown").isNull());
    }

private:
    static void write(const QString &path, const QByteArray &contents)
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(contents), contents.size());
    }
};

QTEST_MAIN(SquidCtlTests)
#include "squidctl_tests.moc"

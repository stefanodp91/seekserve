#include "seekserve/alert_dispatcher.hpp"

#include "seekserve/logger.hpp"

namespace seekserve {

AlertDispatcher::~AlertDispatcher() {
    stop();
}

void AlertDispatcher::start(lt::session& ses) {
    if (running_.exchange(true)) return;

    ses.set_alert_notify([this]() {
        std::lock_guard lock(notify_mu_);
        signalled_ = true;
        notify_cv_.notify_one();
    });

    thread_ = std::thread([this, &ses]() { run(ses); });
}

void AlertDispatcher::stop() {
    if (!running_.exchange(false)) return;

    {
        std::lock_guard lock(notify_mu_);
        notify_cv_.notify_one();
    }

    if (thread_.joinable()) {
        thread_.join();
    }
}

void AlertDispatcher::run(lt::session& ses) {
    logger::debug("AlertDispatcher: started");

    while (running_.load()) {
        {
            // libtorrent signals only when its queue goes from none to one: a
            // signal that came during the handlers is remembered here, or its
            // alert would stay in the queue (app #578). Taken before the
            // alerts are, so one that comes in between is not lost, and with
            // the lock let go: libtorrent signals holding its own.
            std::unique_lock lock(notify_mu_);
            notify_cv_.wait(lock, [this] { return signalled_ || !running_.load(); });
            signalled_ = false;
        }

        if (!running_.load()) break;

        std::vector<lt::alert*> alerts;
        ses.pop_alerts(&alerts);

        std::lock_guard lock(mu_);
        for (const auto* alert : alerts) {
            auto it = handlers_.find(alert->type());
            if (it != handlers_.end()) {
                try {
                    it->second(alert);
                } catch (const std::exception& e) {
                    logger::error("AlertDispatcher: handler exception for alert type {}: {}",
                                  alert->type(), e.what());
                }
            }
        }
    }

    ses.set_alert_notify({});
    logger::debug("AlertDispatcher: stopped");
}

} // namespace seekserve

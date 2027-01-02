#pragma once

namespace seekserve {

// What libtorrent says to a request of resume data.
enum class ResumeAnswer {
    kData,
    kNothingNew,  // only to who asked for what changed
    kFailed,      // the torrent goes
};

// The requests of one torrent libtorrent has not answered yet. An answer does
// not say which of them it is for: where some answers were lost, one asked for
// before may still come, and "nothing new" is none to who asks for the data
// whatever changed (app #701).
class ResumeRequests {
public:
    void asked(bool only_if_changed) { ++(only_if_changed ? if_changed_ : in_any_case_); }

    void answered(ResumeAnswer answer) {
        if (answer != ResumeAnswer::kNothingNew && in_any_case_ > 0) {
            --in_any_case_;
        } else if (if_changed_ > 0) {
            --if_changed_;
        }
    }

    int left() const { return if_changed_ + in_any_case_; }

private:
    int if_changed_ = 0;
    int in_any_case_ = 0;
};

}  // namespace seekserve

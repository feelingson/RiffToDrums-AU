#include <juce_audio_processors/juce_audio_processors.h>
#include <juce_gui_extra/juce_gui_extra.h>
#include "BinaryData.h"
#include "Session.h"
#include <cmath>

namespace rtd {
class Plugin final : public juce::AudioProcessor {
public:
    Plugin() : AudioProcessor(BusesProperties()
          .withInput("Input", juce::AudioChannelSet::stereo(), true)
          .withOutput("Output", juce::AudioChannelSet::stereo(), true)) {}
    const juce::String getName() const override { return "RiffToDrums"; }
    void prepareToPlay(double, int) override {}
    void releaseResources() override {}
    bool isBusesLayoutSupported(const BusesLayout& l) const override {
        const auto in = l.getMainInputChannelSet();
        return in == l.getMainOutputChannelSet() &&
            (in == juce::AudioChannelSet::stereo() || in == juce::AudioChannelSet::mono());
    }
    // Transparent insert. Never copy, examine or modify the input audio.
    void processBlock(juce::AudioBuffer<float>&, juce::MidiBuffer&) override {
        if (auto* host = getPlayHead()) {
            if (const auto p = host->getPosition()) {
                if (const auto b = p->getBpm(); b && std::isfinite(*b) && *b > 0)
                    clock.bpm.store(*b, std::memory_order_relaxed);
                if (const auto t = p->getTimeSignature(); t && t->numerator > 0 && t->numerator < 256
                    && t->denominator > 0 && t->denominator < 256)
                    clock.meter.store(t->numerator * 256 + t->denominator, std::memory_order_relaxed);
                if (const auto q = p->getPpqPosition(); q && std::isfinite(*q))
                    clock.beat.store(*q, std::memory_order_relaxed);
            }
        }
    }
    bool acceptsMidi() const override { return false; }
    bool producesMidi() const override { return false; }
    bool isMidiEffect() const override { return false; }
    double getTailLengthSeconds() const override { return 0; }
    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram(int) override {}
    const juce::String getProgramName(int) override { return "Studio"; }
    void changeProgramName(int,const juce::String&) override {}
    bool hasEditor() const override { return true; }
    juce::AudioProcessorEditor* createEditor() override;
    void getStateInformation(juce::MemoryBlock& block) override {
        std::scoped_lock lock(state->guard);
        const auto& s = state->json;
        if (s.empty()) block.replaceAll("{}",2);
        else block.replaceAll(s.data(),s.size());
    }
    void setStateInformation(const void* data, int length) override {
        state->restore(static_cast<const char*>(data),length);
    }
    Clock clock;
    std::shared_ptr<State> state = std::make_shared<State>();
    // Keep the loaded riff and edits when the Logic editor window is closed.
    View view;
};
class Editor final : public juce::AudioProcessorEditor, private juce::Timer {
public:
    explicit Editor(Plugin& instance) : AudioProcessorEditor(instance), plugin(instance) {
        if (!plugin.view)
            plugin.view = create(BinaryData::Studio_html, BinaryData::Studio_htmlSize, plugin.state);
        native.setView(plugin.view.get());
        addAndMakeVisible(native);
        setResizable(true,true);
        setResizeLimits(740,420,2100,1400);
        setSize(1100,620);
        startTimerHz(10);
    }
    ~Editor() override {
        stopTimer();
        hide(plugin.view.get());
        native.setView(nullptr);
    }
    void resized() override { native.setBounds(getLocalBounds().reduced(0, 5)); }
    void timerCallback() override {
        tick(plugin.view.get(),plugin.clock);
        if (plugin.state->dirty.exchange(false))
            plugin.updateHostDisplay(juce::AudioProcessorListener::ChangeDetails{}.withNonParameterStateChanged(true));
    }
private:
    Plugin& plugin;
    juce::NSViewComponent native;
};
juce::AudioProcessorEditor* Plugin::createEditor() { return new Editor(*this); }
}
juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new rtd::Plugin(); }

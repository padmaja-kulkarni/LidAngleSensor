//
//  AppDelegate.m
//  LidAngleSensor
//
//  Created by Sam on 2025-09-06.
//

#import "AppDelegate.h"
#import "LidAngleSensor.h"
#import "CreakAudioEngine.h"
#import "ThereminAudioEngine.h"
#import "NSLabel.h"

typedef NS_ENUM(NSInteger, AudioMode) {
    AudioModeCreak,
    AudioModeTheremin
};

@interface AppDelegate ()
@property (strong, nonatomic) LidAngleSensor *lidSensor;
@property (strong, nonatomic) CreakAudioEngine *creakAudioEngine;
@property (strong, nonatomic) ThereminAudioEngine *thereminAudioEngine;
@property (strong, nonatomic) NSLabel *statusLabel;
@property (strong, nonatomic) NSButton *audioToggleButton;
@property (strong, nonatomic) NSSegmentedControl *modeSelector;
@property (strong, nonatomic) NSTimer *updateTimer;
@property (nonatomic, assign) AudioMode currentAudioMode;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    self.currentAudioMode = AudioModeCreak;
    [self createWindow];
    [self initializeLidSensor];
    [self initializeAudioEngines];
    [self startUpdatingDisplay];
}

- (void)applicationWillTerminate:(NSNotification *)aNotification {
    [self.updateTimer invalidate];
    [self.lidSensor stopLidAngleUpdates];
    [self.creakAudioEngine stopEngine];
    [self.thereminAudioEngine stopEngine];
}

- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app {
    return YES;
}

- (void)createWindow {
    NSRect windowFrame = NSMakeRect(100, 100, 400, 320);
    self.window = [[NSWindow alloc] initWithContentRect:windowFrame
                                              styleMask:NSWindowStyleMaskTitled |
                                                       NSWindowStyleMaskClosable |
                                                       NSWindowStyleMaskMiniaturizable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];

    [self.window setTitle:@"MacBook Lid Angle Sensor"];
    [self.window makeKeyAndOrderFront:nil];
    [self.window center];

    NSView *contentView = [[NSView alloc] initWithFrame:windowFrame];
    [self.window setContentView:contentView];

    // Roast label — big and bold, centered
    self.statusLabel = [[NSLabel alloc] init];
    [self.statusLabel setStringValue:@"Detecting sensor..."];
    [self.statusLabel setFont:[NSFont systemFontOfSize:28 weight:NSFontWeightBold]];
    [self.statusLabel setAlignment:NSTextAlignmentCenter];
    [self.statusLabel setTextColor:[NSColor systemOrangeColor]];
    [contentView addSubview:self.statusLabel];

    // Mode selector (Creak / Theremin)
    self.modeSelector = [[NSSegmentedControl alloc] init];
    [self.modeSelector setSegmentCount:2];
    [self.modeSelector setLabel:@"Creak" forSegment:0];
    [self.modeSelector setLabel:@"Theremin" forSegment:1];
    [self.modeSelector setSelectedSegment:0];
    [self.modeSelector setTarget:self];
    [self.modeSelector setAction:@selector(modeChanged:)];
    [self.modeSelector setTranslatesAutoresizingMaskIntoConstraints:NO];
    [contentView addSubview:self.modeSelector];

    // Start/Stop audio button
    self.audioToggleButton = [[NSButton alloc] init];
    [self.audioToggleButton setTitle:@"Start Audio"];
    [self.audioToggleButton setBezelStyle:NSBezelStyleRounded];
    [self.audioToggleButton setTarget:self];
    [self.audioToggleButton setAction:@selector(toggleAudio:)];
    [self.audioToggleButton setTranslatesAutoresizingMaskIntoConstraints:NO];
    [contentView addSubview:self.audioToggleButton];

    [NSLayoutConstraint activateConstraints:@[
        // Roast label — vertically centered in the upper portion
        [self.statusLabel.centerXAnchor constraintEqualToAnchor:contentView.centerXAnchor],
        [self.statusLabel.centerYAnchor constraintEqualToAnchor:contentView.centerYAnchor constant:-40],
        [self.statusLabel.widthAnchor constraintLessThanOrEqualToAnchor:contentView.widthAnchor constant:-40],

        // Mode selector — above Start Audio
        [self.modeSelector.bottomAnchor constraintEqualToAnchor:self.audioToggleButton.topAnchor constant:-12],
        [self.modeSelector.centerXAnchor constraintEqualToAnchor:contentView.centerXAnchor],
        [self.modeSelector.widthAnchor constraintEqualToConstant:200],
        [self.modeSelector.heightAnchor constraintEqualToConstant:28],

        // Start Audio — pinned to bottom
        [self.audioToggleButton.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-20],
        [self.audioToggleButton.centerXAnchor constraintEqualToAnchor:contentView.centerXAnchor],
        [self.audioToggleButton.widthAnchor constraintEqualToConstant:120],
        [self.audioToggleButton.heightAnchor constraintEqualToConstant:32],
    ]];
}

- (void)initializeLidSensor {
    self.lidSensor = [[LidAngleSensor alloc] init];

    if (!self.lidSensor.isAvailable) {
        [self.statusLabel setStringValue:@"Sensor not available"];
        [self.statusLabel setTextColor:[NSColor systemRedColor]];
    }
}

- (void)initializeAudioEngines {
    self.creakAudioEngine = [[CreakAudioEngine alloc] init];
    self.thereminAudioEngine = [[ThereminAudioEngine alloc] init];

    if (!self.creakAudioEngine || !self.thereminAudioEngine) {
        [self.audioToggleButton setEnabled:NO];
    }
}

- (IBAction)toggleAudio:(id)sender {
    id currentEngine = [self currentAudioEngine];
    if (!currentEngine) return;

    if ([currentEngine isEngineRunning]) {
        [currentEngine stopEngine];
        [self.audioToggleButton setTitle:@"Start Audio"];
    } else {
        [currentEngine startEngine];
        [self.audioToggleButton setTitle:@"Stop Audio"];
    }
}

- (IBAction)modeChanged:(id)sender {
    NSSegmentedControl *control = (NSSegmentedControl *)sender;
    AudioMode newMode = (AudioMode)control.selectedSegment;

    id currentEngine = [self currentAudioEngine];
    BOOL wasRunning = [currentEngine isEngineRunning];
    if (wasRunning) [currentEngine stopEngine];

    self.currentAudioMode = newMode;

    if (wasRunning) {
        [[self currentAudioEngine] startEngine];
        [self.audioToggleButton setTitle:@"Stop Audio"];
    } else {
        [self.audioToggleButton setTitle:@"Start Audio"];
    }
}

- (id)currentAudioEngine {
    switch (self.currentAudioMode) {
        case AudioModeTheremin: return self.thereminAudioEngine;
        default:                return self.creakAudioEngine;
    }
}

- (void)startUpdatingDisplay {
    self.updateTimer = [NSTimer scheduledTimerWithTimeInterval:0.016
                                                        target:self
                                                      selector:@selector(updateAngleDisplay)
                                                      userInfo:nil
                                                       repeats:YES];
}

- (void)updateAngleDisplay {
    if (!self.lidSensor.isAvailable) return;

    double angle = [self.lidSensor lidAngle];

    if (angle == -2.0) {
        [self.statusLabel setStringValue:@"Failed to read sensor data"];
        [self.statusLabel setTextColor:[NSColor systemOrangeColor]];
        return;
    }

    [[self currentAudioEngine] updateWithLidAngle:angle];

    NSString *status;
    if (angle < 55.0) {
        status = @"Oh. We're doing this.";
    } else if (angle < 65.0) {
        status = @"Half open, half committed.";
    } else if (angle < 75.0) {
        status = @"Still thinking about it..";
    } else if (angle < 85.0) {
        status = @"Procrastination mode.";
    } else if (angle < 95.0) {
        status = @"Time for 47 tabs.";
    } else {
        status = @"Work. Coward. Work.";
    }

    [self.statusLabel setStringValue:status];
    [self.statusLabel setTextColor:[NSColor systemOrangeColor]];
}

@end

//
//  ThereminAudioEngine.m
//  LidAngleSensor
//
//  Created by Sam on 2025-09-06.
//

#import "ThereminAudioEngine.h"
#import <AudioToolbox/AudioToolbox.h>

// Volume mapping constants
static const double kMinAngle = 0.0;     // degrees - closed lid (silent)
static const double kMaxAngle = 135.0;   // degrees - fully open lid (full volume)

// Smoothing constants
static const double kAngleSmoothingFactor = 0.1;
static const double kVelocitySmoothingFactor = 0.3;
static const double kMovementThreshold = 0.3;
static const double kVelocityDecayFactor = 0.7;
static const double kAdditionalDecayFactor = 0.85;
static const double kMovementTimeoutMs = 100.0;

@interface ThereminAudioEngine ()

@property (nonatomic, strong) AVAudioEngine *audioEngine;
@property (nonatomic, strong) AVAudioPlayerNode *playerNode;
@property (nonatomic, strong) AVAudioMixerNode *mixerNode;
@property (nonatomic, strong) AVAudioFile *audioFile;

@property (nonatomic, assign) double lastLidAngle;
@property (nonatomic, assign) double smoothedLidAngle;
@property (nonatomic, assign) double lastUpdateTime;
@property (nonatomic, assign) double smoothedVelocity;
@property (nonatomic, assign) double currentVolume;
@property (nonatomic, assign) BOOL isFirstUpdate;
@property (nonatomic, assign) NSTimeInterval lastMovementTime;

@end

@implementation ThereminAudioEngine

- (instancetype)init {
    self = [super init];
    if (self) {
        _isFirstUpdate = YES;
        _lastUpdateTime = CACurrentMediaTime();
        _lastMovementTime = CACurrentMediaTime();
        _lastLidAngle = 0.0;
        _smoothedLidAngle = 0.0;
        _smoothedVelocity = 0.0;
        _currentVolume = 0.0;

        if (![self setupAudioEngine]) {
            NSLog(@"[ThereminAudioEngine] Failed to setup audio engine");
            return nil;
        }
        if (![self loadAudioFile]) {
            NSLog(@"[ThereminAudioEngine] Failed to load audio file");
            return nil;
        }
    }
    return self;
}

- (void)dealloc {
    [self stopEngine];
}

#pragma mark - Setup

- (BOOL)setupAudioEngine {
    self.audioEngine = [[AVAudioEngine alloc] init];
    self.playerNode = [[AVAudioPlayerNode alloc] init];
    self.mixerNode = self.audioEngine.mainMixerNode;
    [self.audioEngine attachNode:self.playerNode];
    return YES;
}

- (BOOL)loadAudioFile {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"bbt_video" ofType:@"mp3"];
    if (!path) {
        NSLog(@"[ThereminAudioEngine] Could not find bbt_video.mp3");
        return NO;
    }

    NSError *error;
    self.audioFile = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:path] error:&error];
    if (!self.audioFile) {
        NSLog(@"[ThereminAudioEngine] Failed to load bbt_video.mp3: %@", error.localizedDescription);
        return NO;
    }

    AVAudioFormat *fileFormat = self.audioFile.processingFormat;
    [self.audioEngine connect:self.playerNode to:self.mixerNode format:fileFormat];
    return YES;
}

#pragma mark - Engine Control

- (void)startEngine {
    if (self.isEngineRunning) return;

    NSError *error;
    if (![self.audioEngine startAndReturnError:&error]) {
        NSLog(@"[ThereminAudioEngine] Failed to start: %@", error.localizedDescription);
        return;
    }

    // Read file into buffer and loop
    self.audioFile.framePosition = 0;
    AVAudioFrameCount frameCount = (AVAudioFrameCount)self.audioFile.length;
    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:self.audioFile.processingFormat
                                                             frameCapacity:frameCount];
    if (![self.audioFile readIntoBuffer:buffer error:&error]) {
        NSLog(@"[ThereminAudioEngine] Failed to read into buffer: %@", error.localizedDescription);
        return;
    }

    [self.playerNode scheduleBuffer:buffer atTime:nil options:AVAudioPlayerNodeBufferLoops completionHandler:nil];
    self.playerNode.volume = 0.0;
    [self.playerNode play];

    NSLog(@"[ThereminAudioEngine] Started bbt_video.mp3");
}

- (void)stopEngine {
    if (!self.isEngineRunning) return;
    [self.playerNode stop];
    [self.audioEngine stop];
}

- (BOOL)isEngineRunning {
    return self.audioEngine.isRunning;
}

#pragma mark - Lid Angle Processing

- (void)updateWithLidAngle:(double)lidAngle {
    double currentTime = CACurrentMediaTime();

    if (self.isFirstUpdate) {
        self.lastLidAngle = lidAngle;
        self.smoothedLidAngle = lidAngle;
        self.lastUpdateTime = currentTime;
        self.lastMovementTime = currentTime;
        self.isFirstUpdate = NO;
        [self applyVolumeForVelocity:0.0];
        return;
    }

    double deltaTime = currentTime - self.lastUpdateTime;
    if (deltaTime <= 0 || deltaTime > 1.0) {
        self.lastUpdateTime = currentTime;
        return;
    }

    self.smoothedLidAngle = (kAngleSmoothingFactor * lidAngle) +
                            ((1.0 - kAngleSmoothingFactor) * self.smoothedLidAngle);

    double deltaAngle = self.smoothedLidAngle - self.lastLidAngle;
    double instantVelocity;
    if (fabs(deltaAngle) < kMovementThreshold) {
        instantVelocity = 0.0;
    } else {
        instantVelocity = fabs(deltaAngle / deltaTime);
        self.lastLidAngle = self.smoothedLidAngle;
    }

    if (instantVelocity > 0.0) {
        self.smoothedVelocity = (kVelocitySmoothingFactor * instantVelocity) +
                                ((1.0 - kVelocitySmoothingFactor) * self.smoothedVelocity);
        self.lastMovementTime = currentTime;
    } else {
        self.smoothedVelocity *= kVelocityDecayFactor;
    }

    if ((currentTime - self.lastMovementTime) > (kMovementTimeoutMs / 1000.0)) {
        self.smoothedVelocity *= kAdditionalDecayFactor;
    }

    self.lastUpdateTime = currentTime;
    [self applyVolumeForVelocity:self.smoothedVelocity];
}

- (void)applyVolumeForVelocity:(double)velocity {
    if (!self.isEngineRunning) return;
    static const double kDeadzone = 1.0;
    double volume = (velocity >= kDeadzone) ? 1.0 : 0.0;
    self.currentVolume = volume;
    self.playerNode.volume = (float)volume;
}

- (void)setAngularVelocity:(double)velocity {
    self.smoothedVelocity = velocity;
}

#pragma mark - Property Accessors

- (double)currentVelocity {
    return self.smoothedVelocity;
}

- (double)currentFrequency {
    return 0.0;
}

@end

"""Bounded semantics for a voluntary audio route case. No I/O or authority."""
from dataclasses import dataclass
@dataclass
class Episode:
    state:str="quiet"
    attempts:int=0
    visible:bool=False
    deadline:float|None=None
    def update(self,when,event):
        if self.deadline is not None and when>=self.deadline:
            self.state="unknown";self.deadline=None;self.visible=False
        if event=="audio_request" and self.attempts==0:
            self.state="checking";self.deadline=when+8
        elif event=="route_mismatch" and self.state=="checking":
            self.state="offer_route";self.deadline=None
        elif event in ("wrong_stream","target_changed","deny","cannot_hear","gone","stale","intentional"):
            self.state={"wrong_stream":"invalidated","target_changed":"invalidated","deny":"declined","cannot_hear":"unresolved","gone":"restored_external","stale":"unknown","intentional":"quiet"}[event]
            self.deadline=None;self.visible=False
        elif event=="no_stream" and self.state=="checking":
            self.state="guide_playback";self.deadline=None;self.visible=False
        elif event=="approved_revalidated" and self.state=="offer_route" and not self.attempts:
            self.attempts=1;self.state="verifying";self.deadline=when+8
        elif event=="signal_on_target" and self.state=="verifying":
            self.state="signal_verified";self.deadline=None;self.visible=False
        elif event=="heard" and self.state=="signal_verified":
            self.state="confirmed_by_user";self.deadline=None;self.visible=False
        elif event in ("dismiss","snooze"):
            self.visible=False
        return self.state

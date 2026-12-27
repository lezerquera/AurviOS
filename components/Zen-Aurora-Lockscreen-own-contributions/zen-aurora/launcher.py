#!/usr/bin/python3
"""Launch the original Zen tarball from its official user installation path.
Aurora is an independent managed profile resource; existing profiles stay intact.
"""
import configparser
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile

SEED=Path('/opt/zen-browser')
RES=Path('/usr/share/aurvi-zen-aurora')
HOME_PAGE='https://aurvios.org/'
LEGACY_CSS='114fb0b4ec0df2b5a37cb205dcf93a636529afde572ae4489d087dacd263562a'
BYPASS={'-p','--p','-profile','--profile','-profilemanager','--profilemanager','-createprofile','--createprofile','--version','-v','--help','-h','--headless','-headless','--screenshot','-screenshot'}

def install_path(home, seed=SEED):
    # This is the directory used by Zen's own native tarball installer.
    root=home/'.tarball-installations'
    app=root/'zen'
    root.mkdir(mode=0o700,parents=True,exist_ok=True)
    fd=os.open(root/'.aurvi-zen-install.lock',os.O_CREAT|os.O_RDWR|os.O_NOFOLLOW,0o600)
    with os.fdopen(fd,'r+') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        if app.exists():
            if not (app/'zen').is_file() or not os.access(app/'zen',os.X_OK):
                raise RuntimeError('Existing Zen installation incomplete; use the official installer to repair it.')
            return app
        if not (seed/'zen').is_file() or not (seed/'updater').is_file():
            raise RuntimeError('Zen seed missing; install Zen from its official Linux download.')
        staging=Path(tempfile.mkdtemp(prefix='.aurvi-new-',dir=root))
        try:
            shutil.copytree(seed,staging/'zen',symlinks=True)
            # Never copy a root-owned installation into place with a non-writable owner.
            if not os.access(staging/'zen',os.W_OK) or not os.access(staging/'zen'/'zen',os.W_OK):
                raise RuntimeError('Cannot create user-writable Zen installation.')
            (staging/'zen').rename(app)
        finally:
            if staging.exists():shutil.rmtree(staging)
    return app

def app_info(app):
    cfg=configparser.ConfigParser(interpolation=None)
    cfg.read(app/'application.ini')
    return cfg.get('App','Version',fallback=''),cfg.get('App','BuildID',fallback='')

def prefs_for_new_profile(app):
    version,build=app_info(app)
    prefs={
        'toolkit.legacyUserProfileCustomizations.stylesheets':True,
        'browser.tabs.inTitlebar':0,
        'browser.startup.homepage':HOME_PAGE,
        'browser.startup.page':1,
        'browser.startup.firstrunSkipsHomepage':True,
        'startup.homepage_welcome_url':HOME_PAGE,
        'zen.welcome-screen.seen':True,
        'zen.welcome-screen.always-show':False,
    }
    # Mark only the already installed build, not future updates, as seen.
    if version and build:
        prefs['zen.updates.last-version']=version
        prefs['zen.updates.last-build-id']=build
    return ''.join('user_pref('+json.dumps(k)+', '+json.dumps(v)+');\n' for k,v in prefs.items())

def managed_profile(home,config,app,res=RES):
    root=config/'aurvi-zen';profile=root/'default'
    if not (res/'userChrome.css').is_file():return None
    if not profile.is_dir() and any(p.exists() for p in (home/'.zen',config/'zen',config/'capsule-zen')):
        return None  # Respect separately created Zen profiles.
    root.mkdir(mode=0o700,parents=True,exist_ok=True)
    fd=os.open(root/'.seed.lock',os.O_CREAT|os.O_RDWR|os.O_NOFOLLOW,0o600)
    with os.fdopen(fd,'r+') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        if not profile.exists():
            staging=Path(tempfile.mkdtemp(prefix='.seed-',dir=root))
            try:
                chrome=staging/'chrome';chrome.mkdir(mode=0o700)
                # R2's theme package remains the source of truth.
                (chrome/'userChrome.css').symlink_to(res/'userChrome.css')
                (staging/'prefs.js').write_text(prefs_for_new_profile(app),encoding='utf-8')
                staging.rename(profile)
            finally:
                if staging.exists():shutil.rmtree(staging)
        else:
            # Upgrade only the exact, unedited Aurora CSS of our private candidate.
            # Do not touch userContent.css, personal preferences, tabs or other profiles.
            css=profile/'chrome/userChrome.css'
            if css.is_file() and not css.is_symlink() and hashlib.sha256(css.read_bytes()).hexdigest()==LEGACY_CSS:
                tmp=css.with_name('.aurvi-css-'+str(os.getpid()))
                try:
                    tmp.symlink_to(res/'userChrome.css')
                    os.replace(tmp,css)
                finally:tmp.unlink(missing_ok=True)
    return profile

def main():
    if os.geteuid()==0:raise SystemExit('Zen must run as the desktop user.')
    home=Path.home()
    config=Path(os.environ.get('XDG_CONFIG_HOME') or home/'.config')
    if not config.is_absolute():raise SystemExit('XDG_CONFIG_HOME must be absolute')
    app=install_path(home)
    exe=app/'zen';args=sys.argv[1:]
    if any(a.lower().split('=',1)[0] in BYPASS for a in args):
        os.execv(exe,[str(exe),*args])
    profile=managed_profile(home,config,app)
    # No explicit URL on the first ordinary launch: Zen treats it as an external
    # link and can open Little Zen. Its own homepage/welcome preferences do the work.
    os.execv(exe,[str(exe),*(['--profile',str(profile)] if profile else []),*args])
if __name__=='__main__':main()

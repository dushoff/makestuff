## More makestuff/makestuff weirdness
-include makestuff/exclude.mk
-include exclude.mk

######################################################################

## github

# ghrepo_private ghrepo_public
ghrepo_%: | .git commit.time
	gh repo create $(repoName) --$* --source=. --remote=origin --push

## Change visibility of the current (origin) repo
## Making a repo private loses its stars and watchers
gh_publicize:
	gh repo edit --visibility public
gh_privatize:
	gh repo edit --visibility private

## Rename the current (origin) repo on github; gh also resets origin url
## Does not rename the local directory; old URL redirects
%.rrename:
	gh repo rename $* --yes
	git remote get-url origin

## Point a stale clone at a renamed repo (keeps https/ssh form and .git)
## setrepo replaces owner/repo in origin url with shell variable $new
setrepo = git remote set-url origin `git remote get-url origin | new=$$new perl -pe 's|[^/:]+/[^/]+?(\.git)?$$|$$ENV{new}$$1|'` && git remote get-url origin

## newname.rset: same owner, new name
%.rset:
	new=`git remote get-url origin | perl -ne 'print $$1 if m|([^/:]+)/[^/]+$$|'`/$* && $(setrepo)

## v1.0.rrelease: github release (and tag) of the pushed default branch
## Triggers zenodo archive/DOI if the repo is switched on there
## Refuses if there are unpushed commits (github would release without them)
%.rrelease:
	git fetch -q && test -z "`git log --oneline @{u}..`" || (echo "Unpushed commits; push first" && false)
	gh release create $* --generate-notes
	git fetch --tags

## zdoi: zenodo DOIs (latest version and concept/all-versions) for this repo
## Uses the github repo id (survives renames) via zenodo's badge redirect
zdoi:
	@rec=`curl -sI https://zenodo.org/badge/latestdoi/\`gh api 'repos/{owner}/{repo}' --jq .id\` | perl -ne 'print $$1 if /^location:.*zenodo\.(\d+)/i'`; \
	test -n "$$rec" || (echo "No zenodo record found" && false) && \
	curl -s https://zenodo.org/api/records/$$rec | jq -r '"\(.metadata.title)\nversion:  https://doi.org/\(.doi)\nconcept:  https://doi.org/\(.conceptdoi)\nrecord:   \(.links.self_html)"'

## rtrace: ask github where the repo lives now (follows redirects; handles transfers too)
rtrace:
	new=`gh api 'repos/{owner}/{repo}' --jq .full_name` && $(setrepo)

initBranch ?= main
.git:
	git init -b $(initBranch)

ghput = gh api --method PUT
## jsonaccept = Accept: application/vnd.github+json ## Not really needed, and causes parsing errors

Ignore += *.invite
## This could be generalized to other roles, e.g.
## %.push.invite:
%.invite: 
	$(ghput) repos/$(repoonly)/collaborators/$* \
	-f permission=push > $@

## checkgh: checkgh.log
ghInvites ghTeam:
	@echo Invitations:
	@gh api repos/{owner}/{repo}/invitations --jq '.[].invitee.login'
	@echo
	@echo Collaborators:
	@gh api repos/{owner}/{repo}/collaborators --jq '.[].login'

ghCollab:
	@echo Collaborators:
	@gh api --paginate repos/{owner}/{repo}/collaborators --jq '.[].login'

## Claude made an affiliation suggestion:
## @gh api --paginate 'repos/{owner}/{repo}/collaborators?affiliation=all' --jq '.[].login'

ghContrib:
	@echo Contributors:
	@gh api repos/{owner}/{repo}/contributors --jq '.[].login'

######################################################################

### Push and pull

branch:
	@echo $(BRANCH)
	git branch

sourceTouch = touch $(word 1, $(Sources))

Ignore += commit.time commit.default
commit.time: $(Sources)
	$(MAKE) exclude
	-git add -f $? $(filter .gitignore, $(Sources))
	## Archive: tracked and committed, but not prerequisites (no remaking)
	-git add -f $(wildcard $(Archive))
	(head -1 ~/.commitnow > $@ && echo " ~/.commitnow" >> $@) || echo Autocommit > $@
	echo "## $(CURDIR)" >> $@
	!(git commit --dry-run >> $@) || (perl -pi -e 's/^/#/ unless $$.==1' $@ && $(MSEDIT)) || ($(RM) $@; false)
	$(git_check) || (perl -ne 'print unless /^#/' $@ | git commit -F -) || ($(RM) $@; false)
	date >> $@

pull: commit.time
	git pull
	touch $<

commit.default: $(Sources)
	git add -f $^ 
	-git commit -m "commit.default"
	touch $@
	touch commit.time

autocommit:
	$(MAKE) exclude
	$(git_check) || git commit -am "autocommit from git.mk"
	git status .

Ignore += *.autocommit
.PRECIOUS: %.autocommit
%.autocommit: $(Sources)
	git add -f $? 
	-git commit -m "$* autocommit"
	touch commit.time
	$(touch)

%.autosync: %.autocommit
	$(MAKE) sync

## For finalizing reports
%.autoup: %.autocommit
	git push
	touch up.time

noreport: 
	$(MAKE) report.md.theirs.pick

######################################################################

## parallel directories
## not part of all.time by default because sometimes updated in parallel
$(pardirs):
	cd .. && $(MAKE) $@
	- cd ../$@ &&  $(MAKE) Makefile
	ls ../$@ > $(null) && $(LNF) ../$@ .

Ignore += up.time all.time
## Experimenting 2025 Aug 23 (Sat)
## commit.time is redundant for work, but not as a dependency
up.time: commit.time
	$(MAKE) pull
	$(MAKE) pushup
	touch $@

alldirs += makestuff

pardirpull: $(pardirs:%=%.pull) makestuff.pull
parpull: pull pardirpull

######################################################################

## 2020 Jul 19 (Sun) Don't automatically try to sync things that
## haven't been cloned yet
## malldirs are alldirs that have already been made
## pullall might fill in things that aren't here
## Changed order 2026 Sep 04 (Fri), does that avoid errors from empty commits?
malldirs = $(filter $(alldirs), $(wildcard *))
all.time: exclude $(malldirs:%=%.all) up.time
	touch $@
	git status .

Ignore += *.all
makestuff.all: %.all: %
	cd $* && $(MAKE) up.time

## Should there be a dependency here? Better chaining?
%.all: 
	$(MAKE) $* $*/Makefile && cd $* && $(MAKE) makestuff && $(MAKE) all.time

## No idea what add -u is supposed to do. What if I added a dot?
## Also it doesn't work, where commit -am seems to.
addall:
	git add -u
	git add -f $(Sources)

tsync:
	$(sourceTouch)
	$(MAKE) up.time

forcesync: addall tsync

%.forcesync:
	cd $* && $(MAKE) forcesync

######################################################################

pullall: $(alldirs:%=%.pullall)
	$(MAKE) pull

makestuff.pullall: makestuff.pull ;

%.pullall: 
	$(MAKE) $* && $(MAKE) $*/Makefile 
	cd $* && $(MAKE) makestuff && $(MAKE) makestuff && $(MAKE) makestuff.pull
	cd $* && ($(MAKE) pullall || $(MAKE) pull || git pull)

## 2020 May 23 (Sat) ## Different from above? Worse than below?
## Maybe what is wanted is commit (to check for merge?)
## Or nothing (since pull merges)
pullstuff: $(malldirs:%=%.pullstuff)

makestuff.pullstuff: makestuff.pull ;

%.pullstuff: 
	$(MAKE) $* && cd $* && $(MAKE) makestuff && ($(MAKE) pullstuff || $(MAKE) makestuff.pull || (cd makestuff && $(MAKE) pull))

######################################################################

all.exclude: makestuff.exclude $(malldirs:%=%.allexclude) exclude ;
makestuff.allexclude: ;
%.allexclude:
	cd $* && $(MAKE) all.exclude
%.exclude: 
	cd $* && $(MAKE) exclude

sync: 
	-$(RM) up.time
	$(MAKE) up.time
	git status

## Use for first push if not linked to a branch
## push.main is the right target for new repos
push.%: commit.time
	git push -u origin $*

## Use pullup to add stuff to routine pulls
## without adding to all pulls; maybe not useful?
## 2022 Aug 05 (Fri) added submodule incantation
## 2023 Jan 29 (Sun) subtracted submodule incantation; add it manually to submodule directories
## 2025 Jan 24 (Fri) pullup is used now for rclone; use it for manual pulls but not for pulls that are required just to push

pullup: pull

modupdate = git submodule update -i
pullmods: pullup
	$(modupdate)

## 2022 Sep 01 (Thu)
## This doesn't work for new, blank repos and I don't know why
## I also don't know if the whole origin branch stuff is helping anyone
pushup:
	git push -u origin $(BRANCH)

git_check:
	$(git_check)

######################################################################

Ignore += *.setbranch
%.setbranch:
	$(RM) *.setbranch
	git checkout $* 
	$(touch)

######################################################################

%.status: %
	cd $< && git status

%.sync: %
	cd $< && $(MAKE) sync

%.pull: %
	cd $< && ($(MAKE) pull || git pull)

%.push: %
	cd $< && $(MAKE) up.time

git_check = git diff-index --quiet HEAD -- .

######################################################################

## git push; make things and add them to the repo

%.gp: % git_push
	cp $* git_push
	git add -f git_push/$*
	$(sourceTouch)

git_push:
	$(mkdir)

## Update everything that's already in the directory
gpobjects = $(wildcard git_push/*)
gptargets = $(gpobjects:git_push/%=%.gp)
gptargets: $(gptargets)

######################################################################

## Unify some of these by recipe
## use a better touch command

## 2020 Nov 11 (Wed) an alternative name for git_push
## 2026 Jul 28 (Tue) Updating to handle things taken directly from subdirectories
%.op: % | outputs
	- $(CPF) $* outputs
	git add -f outputs/$(notdir $*)
	$(sourceTouch)

## Not used much and I'm not in touch with motivation 2026 Jul 28 (Tue)
## Apparently meant to copy a whole directory
%.opdir: % | outputs
	- $(RMR) outputs/$*
	- $(CPR) $* outputs
	git add -f outputs/$*
	$(sourceTouch)

## auto-docs causes conflict in dataviz
outputs:
	$(mkdir)

%.docs: % | docs
	- cp $* docs
	git add -f docs/$(notdir $*)
	$(sourceTouch)

## Commented out because of stupid dataviz conflict 2021 Nov 02 (Tue)
## Commented back in because I suspect I fixed dataviz? Or at least qmee
docs: ; $(mkdir)

Ignore += temp
%.temp: % | temp
	- cp $* $|

temp: ; $(mkdir)

######################################################################

## Recipes for new directories
define projectDir
	$(MAKE) pullup
	$(mkdir)
	cp makestuff/project.Makefile $@/Makefile
endef

######################################################################

## Make an empty pages directory when necessary; or else attaching existing one
Ignore += pages
pages:
	git clone --branch gh-pages `git remote get-url origin` $@

pages/pagebranch:
	cd $(dir $@) && (git checkout gh-pages || $(createpages))
	touch $@

%.pages: % pages
	- $(CPF) $* pages
	git add -f pages/$*
	$(sourceTouch)

gitarchive/%: gitarchive
gitarchive:
	$(mkdir)
trackedTargets += $(wildcard gitarchive/*)

######################################################################

## Deprecate this for docs/-based directories 2021 Ақп 02 (Сс)
## Deleting a bunch of pages stuff 2024 Jul 16 (Tue)

######################################################################

%.gitpull:
	$(MAKE) $*
	cd $* && git pull

%.branchdir:
	git clone `git remote get-url origin` $*

##################################################################

# Special files

~/.config/git:
	$(mkdir)

%/target.mk:
	$(CP) target.mk $*

##################################################################

### Cleaning

remove:
	git rm $(remove)

forget:
	git reset --hard

# Clean all unSourced files (files with extensions only) from directory and repo!!!!
# Dangerous and rarely used
clean_repo:
	git rm --cached --ignore-unmatch $(filter-out $(Sources) $(Archive), $(wildcard *.*))

# Just from directory (also cleans Archive files)
Ignore += .clean_dir
clean_dir:
	-$(RMR) .$@
	mkdir .$@
	$(MV) $(filter-out $(Sources) local.mk $(wildcard *.makestuff), $(wildcard *.*)) .$@

# Fixes untracked files - if you have files included in .gitignore that are present in the repo on github
fix_repo:
	git rm -r --cached .
	git add .
	git commit -m "Fixed untracked files"

$(Outside):
	echo Please get $@ from outside the repo and try again.
	exit 1

######################################################################

%.reset:
	- $(RMR) $*.resetdir
	mv $* $*.resetdir

%.what:
	rm -fr $*.new

######################################################################

## For security breaches
##### Annihilation
## filter-branch is deprecated in favor of git-filter-repo; see annihilate.md
## Also: needs git rm -r to work on a directory
%.annihilate: sync
	git filter-branch --force --index-filter 'git rm --cached --ignore-unmatch $*' --prune-empty --tag-name-filter cat -- --all

forcepush:
	git push origin --force --all
	git push origin --force --tags

## In theory you might want to check things out before doing this one.
gitprune:
	git for-each-ref --format='delete %(refname)' refs/original | git update-ref --stdin
	git reflog expire --expire=now --all
	git gc --prune=now

##################################################################

### Testing

## 2024 Jul 19 (Fri)
## No good reason not to have makestuff linked in dotdir for debugging
## Obviates a lot of weird problems with trying to make that facultative
## To do a "hard" test, use clonedir (right?)
Ignore += dotdir/ clonedir/ cpdir/
define dd_r
	$(MAKE) commit.time
	-/bin/rm -rf $@
	git clone . $@
	[ "$(pardirs)" = "" ] || ( cd $@ && $(LN) $(pardirs:%=../%) .)
	$(stufflink)
endef

## Untested change 2025 Aug 02 (Sat)
stufflink = cd $@ && ln -s ../makestuff .

dotdir: $(Sources)
	$(dd_r)

Ignore += *.dd/
%.dd: $(Sources)
	$(dd_r)

## Note cpdir really means directory (usually); dotdir means the whole repo
## DON'T use cpdir for repos with Sources in subdirectories
## Do use for light applications focused on a particular directory
## Note that I am using it now for pipeR scripts, so that's probably fragile 2021 Jun 27 (Sun)
cpdir: $(filter-out %.script, $(Sources))
	-/bin/rm -rf $@
	$(mkdir)
	cp -r $^ $@

## Still working on rev-parse line
## See older branchdir above; this one seems ambitious 2024 Jul 16 (Tue)
%.makebranchdir: $(Sources)
	$(MAKE) commit.time
	git rev-parse --verify $* || git fetch origin $*:$*
	git clone . $*
	cd $* && git checkout $*
	cd $* && git remote set-url origin `(cd .. && git remote get-url origin)`

clonedir: $(Sources)
	$(MAKE) up.time
	-/bin/rm -rf $@
	git clone `git remote get-url origin` $@
	-cp target.mk $@

sourcedir: $(Sources)
	-/bin/rm -rf $@
	mkdir $@
	tar czf $@.tgz $^
	cp $@.tgz $@
	cd $@ && tar xzf $@.tgz && $(RM) $@.tgz
	-cp target.mk $@

%.localdir: % %.mslink
	-$(CP) local.mk $*

%.mslink: %
	cd $* && (ls makestuff/Makefile || $(LN) ../makestuff)

%.dirtest: 
	$(MAKE) $*.testsetup
	cd $* && $(MAKE) target

## Hacking at this 2026 Oct 02 (Fri)
%.testsetup: %
	- cd $* && $(MAKE) pretest
	cd $* && $(MAKE) Makefile && $(MAKE) makestuff 
	- cd $* && $(MAKE) testsetup
	$(CP) testtarget.mk $*/target.mk || $(CP) target.mk $*

## To open the dirtest final target when appropriate (and properly set up) 
%.vdtest: %.dirtest
	cd $* && $(MAKE) pdftarget

## To make and display files in the all variable
alltest:
	$(MAKE) $(all) && ($(MAKE) $(all:%=%.go) || echo "Warning: alltest made but could not display everything" )
%.alltest: %.dirtest
	$(MAKE) alltest

## Get it? 
%.localtest: % %.localdir %.vdtest ;
%.localltest: % %.localdir %.alltest ;

## This is def. incomplete, but I never use it 2022 Sep 24 (Sat)
testclean:
	-/bin/rm -rf clonedir dotdir

######################################################################

## Advice on how to clone locally not tested 2026 May 18 (Mon)

## UPSTREAM=$(git -C /source/repo remote get-url origin)
## git clone --depth 50 "$UPSTREAM" /dest/repo

######################################################################

## Open the web page associated with the repo
## Not clear why sometimes one of these works, and sometimes the other
hub:
	echo go `git remote get-url origin` | bash 

gitremote = git remote get-url origin
thisrepo = $(shell $(gitremote))
repoonly = $(shell echo $(thisrepo) | sed "s/.*com\///; s/\.git//")
gitremoteopen = echo go `$(gitremote) | perl -pe "s/[.]git$$//"` | bash -i

hupstream:
	$(gitremoteopen)

hup:
	$(gitremote)

%.gr:
	cd $* && $(gitremote)

%.gro:
	cd $* && $(gitremoteopen)

%.hup:
	cd $* && echo 0. $*: && $(MAKE) hup

######################################################################

## Violence

## Remove a submodule
%.rmsub:
	-git rm -f $*
	rm -rf .git/modules/$*
	git config --remove-section submodule.$*

######################################################################

## Stashing

smerge:
	git stash
	git fetch
	git merge
	git stash apply

######################################################################

## Merging

Ignore += *.ours *.theirs *.common

## Look at merge versions
%.common: %
	git show :1:$* > $@

%.ours: %
	git show :2:$* > $@

%.theirs: %
	git show :3:$* > $@

######################################################################

## Pick one 
## ours or theirs

%.pick: %
	$(CP) $* $(basename $*)
	git add $(basename $*)

## Pick rescues
## default copy uses default permissions, which is what is wanted
%.prevpick: 
	$(CP) $*.*.prevfile $*
	git add $*

%.oldpick: 
	$(CP) $*.*.oldfile $*
	git add $*

%.datepick: 
	$(CP) $*.*.datefile $*
	git add $*

Ignore += *.gitdiff
%.gitdiff: %.ours %.theirs
	- $(diff)

######################################################################

## Old files. <fn.ext>.<tag>.oldfile; use .arcfile to skip automatic deletion of other old files

Ignore += *.oldfile *.olddiff *.arcfile
%.oldfile:
	-$(RM) $(basename $*).*.oldfile
	$(oldfile_r)

Ignore += *.oldfile.pdf
%.oldfile.pdf: | %.oldfile
	$(CP) $| $@

%.arcfile: 
	$(oldfile_r)

define oldfile_r
	- $(call hide, $(basename $*))
	-git checkout $(subst .,,$(suffix $*)) -- $(basename $*)
	-cp $(basename $*) $@
	-git checkout HEAD -- $(basename $*)
	- $(call unhide, $(basename $*))
	ls $@
	$(ro)
endef

%.olddiff: %.*.oldfile %
	- $(RM) $*.olddiff
	-$(DIFF) $^ > $*.olddiff
	$(RO) $*.olddiff

######################################################################

## Find the focal file at a particular time
Ignore += *.datefile *.datediff

define datefile_r
	- $(call hide, $(basename $*))
 	- @echo ` \
		git log --before=$(subst .,,$(suffix $*)) -- $(basename $*) \
		| head -1 \
		| sed -e "s/commit //" \
		| xargs -I{} git checkout {} -- $(basename $*) \
	`
	-cp $(basename $*) $@
	-git checkout HEAD -- $(basename $*)
	$(call unhide, $(basename $*))
	ls $@ || (echo Requested version not found && false)
	$(readonly)
endef

%.datefile:
	-$(RM) $(basename $*).*.datefile
	$(datefile_r)

%.datediff: %.*.datefile %
	- $(RM) $*.datediff
	-$(DIFF) $^ > $*.datediff
	$(RO) $*.datediff

######################################################################

## Old versions as ordinary targets, named by a commit or a date
## gitversions += txt:old.TXT makes <base>.<rev>.old.TXT from <base>.txt at <rev>
## <rev> is a commit (d697b6e, HEAD~3); YYYY-MM-DD for the last commit
## to the file by the end of that day; or prev<n> (prev2, prev02) for the
## nth-latest commit to the file, like .prevfile (prev1 matches HEAD)
## <rev> can't contain a dot
## Set gitversions before git.mk is included
## Never remade, so delete the file to refresh a moving target like HEAD

define gitversions_t
Ignore += *.$(2)
%.$(2):
	$$(call gitversion_r,$$(basename $$*).$(1),$$(patsubst .%,%,$$(suffix $$*)))
endef

$(foreach v,$(gitversions),$(eval $(call gitversions_t,$(word 1,$(subst :, ,$(v))),$(word 2,$(subst :, ,$(v))))))

## Shell code printing the commit for <rev> $2, with dates and prev<n>
## counted over commits touching the path(s) $1; also used by lddiff.mk
gitrev_r = case "$2" in \
	(prev*) git rev-list HEAD -- $1 | sed -n "$(patsubst prev%,%,$2)p" ;; \
	([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) \
		git rev-list -1 --before="$2 23:59:59" HEAD -- $1 ;; \
	(*) git rev-parse -q --verify "$2^{commit}" ;; \
	esac

gitversion_r = rev=$$($(call gitrev_r,$1,$2)); \
	test -n "$$rev" || (echo "No version of $1 for '$2'" >&2; false) && \
	git show $$rev:./$1 > $(hiddentarget) && $(unhidetarget)

## Commit, then tag HEAD (annotated) and push the tag: make submitted.gittag
## Tags work as <rev> above (and in .oldfile etc.), so the name
## can't contain a dot, start with prev, or look like a date
%.gittag: commit.time
	@echo "$*" | grep -qE '^[A-Za-z][A-Za-z0-9_-]*$$' || (echo "Bad tag name '$*'" >&2; false)
	@case "$*" in (prev*) echo "Tag name '$*' starts with prev" >&2; false;; esac
	git tag -a $* -m "$*"
	git push origin $*

## Move an existing tag to HEAD (after committing), force-push it, and delete
## ignored files built from the old tag (*.<tag>.*, like proposal.submitted.TXT)
## Other clones keep the old tag until they git fetch --tags --force
%.retag: commit.time
	@echo "$*" | grep -qE '^[A-Za-z][A-Za-z0-9_-]*$$' || (echo "Bad tag name '$*'" >&2; false)
	@case "$*" in (prev*) echo "Tag name '$*' starts with prev" >&2; false;; esac
	git tag -fa $* -m "$*"
	git push -f origin $*
	for f in *.$*.*; do test -f "$$f" && git check-ignore -q "$$f" && $(RM) "$$f"; done; true

## Needs more work, low priority
hashClip:
	printf '%s' "$$(git rev-parse --short=8 HEAD)" | xclip -selection clipboard -in > /dev/null 2>&1

currHash:
	printf '%s\n' "$$(git rev-parse --short=8 HEAD)"

######################################################################

## Go back in time a certain number of _changes_ to the focal file
## For a number of _commits_, use HEAD~n.oldfile (could make a .headfile, but probably won't)
Ignore += *.prevfile *.prevdiff

define prevfile_r
	- $(call hide, $(basename $*))
	- @echo `git log -- $(basename $*) | grep "^commit" | \
		head -$(subst .,,$(suffix $*)) | tail -1 \
		| sed -e "s/commit //" | \
		xargs -I{} git checkout {} -- $(basename $*)`
	-cp $(basename $*) $@
	-git checkout HEAD -- $(basename $*)
	- $(call unhide, $(basename $*))
	ls $@
	$(readonly)
endef

%.prevfile:
	-$(RM) $(basename $*).*.prevfile
	$(prevfile_r)

%.prevdiff: %.*.prevfile %
	- $(RM) $*.prevdiff
	-$(DIFF) $^ > $*.prevdiff
	$(RO) $*.prevdiff

######################################################################

## 2024 Jul 22 (Mon) tf is this?
## Use this for editor/git conflicts; save the conflicted file as .newfile
Ignore += *.newfile *.newdiff
%.newdiff: %.new.diff ;
%.new.diff: %
	- $(RM) $*.newdiff
	-$(DIFF) $**.newfile $* > $*.newdiff
	$(RO) $*.newdiff

######################################################################

## Blame

Ignore += *.blame
%.blame: %
	git blame $* > $@

######################################################################

## Git config (just to remind myself)

store_all:
	git config --global credential.helper 'store'



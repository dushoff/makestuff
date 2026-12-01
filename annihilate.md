Annihilation
============

Removing a file or folder from all of git history (e.g., data that should never have been pushed).

The current `%.annihilate` rule in git.mk uses `git filter-branch`, which git now marks as deprecated in favor of [git-filter-repo](https://github.com/newren/git-filter-repo) (faster, safer; `pip install git-filter-repo` or `apt install git-filter-repo`).

Note also that the current rule uses `git rm --cached` without `-r`, so it won't work on a directory. If using it in the meantime, add `-r`.

Plan for a filter-repo version
------------------------------

filter-repo wants to work on a fresh clone, and removes `origin` as a safety measure. So the idea is to do the rewrite in a clone in a subdirectory, examine it, and only then reconnect and force-push.

Step 1 (one recipe): clone and filter

```make
## make data/sample_data.filter
Ignore += annihilate.dir
%.filter:
	$(RM) -r annihilate.dir
	git clone $(shell git remote get-url origin) annihilate.dir
	cd annihilate.dir && git filter-repo --path $* --invert-paths
```

* Pass `--path` more than once (or use `--paths-from-file`) to drop several things at once
* `--path` matches a directory prefix, so folders work directly
* filter-repo does its own repack/prune, so the `gitprune` step isn't needed
* Should work locally first (`sync`), so the clone reflects everything; or clone the local repo instead of origin, but then only branches present locally will be kept

Step 2 (by hand): examine

```
cd annihilate.dir
git log --oneline --all -- <path>    ## should be empty
git log --oneline | head; ls         ## does everything else look right?
```

Step 3: reconnect and force-push

```make
%.annihilate.push:
	cd annihilate.dir && git remote add origin $(shell git remote get-url origin)
	cd annihilate.dir && git push origin --force --all && git push origin --force --tags
```

Afterwards
----------

* The original working directory (and every other clone, including collaborators') still has the old history. Re-clone (or hard-reset to the new origin); a push from an old clone will resurrect the files.
* Force-pushing requires permission on the remote.
* GitHub can still serve old commits by SHA (cached views, forks, PR refs). For a true purge, contact GitHub Support after the force-push and ask them to remove cached views and dereferenced commits.

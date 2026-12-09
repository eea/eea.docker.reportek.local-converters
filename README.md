# Reportek Local Converters ready to run Docker image

Docker image for Reportek Local Converters

### Supported tags and respective Dockerfile links

  - `:latest` (default), the newest release
  - `:<version>`, ex: `:3.3.3`, see [Releases](https://github.com/eea/eea.docker.reportek.local-converters/releases)

### Base docker image

 - [hub.docker.com](https://registry.hub.docker.com/u/eeacms/reportek-local-converters)

### Source code

  - [github.com](http://github.com/eea/eea.docker.reportek.local-converters)

### Installation

1. Install [Docker](https://www.docker.com/)

## Upgrade

    $ docker pull eeacms/reportek-local-converters

## Releasing

Images are built and pushed to Docker Hub by Jenkins (`Jenkinsfile`). Every branch is built, smoke tested
(`test/smoke.sh`) and scanned with Trivy, but only a tag `<major>.<minor>.<patch>` is released:

1. Bump `VERSION.txt` on `master` (the tag must be the same as `VERSION.txt`).
2. Create the GitHub release, which creates the tag:

       VERSION=$(cat VERSION.txt)
       gh release create "$VERSION" --repo eea/eea.docker.reportek.local-converters --target master --title "$VERSION" --notes "Release $VERSION"

3. The tag build pushes `<version>`, and `latest` when it is the newest release. It then sets `appVersion` of the
   `rn-local-converters` chart in [eea/helm-charts](https://github.com/eea/helm-charts) to the new version and
   releases the chart (patch version, README, `docs/` package and index). Nothing is changed in `eea-fleet`, the new
   version is not rolled out by this. The chart is left alone when its `appVersion` is already the same or newer.

The tagged commit has to be on `master`. A failed tag build can be re-run in Jenkins, pushing and the chart update are safe to repeat.
Fixable HIGH and CRITICAL vulnerabilities fail the build; a finding that is accepted can be listed, with a comment
saying why, in a `.trivyignore` file in the root of the repository.

## Copyright and license

The Initial Owner of the Original Code is European Environment Agency (EEA).
All Rights Reserved.

The Original Code is free software;
you can redistribute it and/or modify it under the terms of the GNU
General Public License as published by the Free Software Foundation;
either version 2 of the License, or (at your option) any later
version.

## Funding

[European Environment Agency (EU)](http://eea.europa.eu)

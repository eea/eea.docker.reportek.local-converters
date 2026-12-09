def notifyBuild() {
  def details = """<h1>${env.JOB_NAME} - Build #${env.BUILD_NUMBER} - ${currentBuild.currentResult}</h1>
                   <p>Check console output at <a href="${env.BUILD_URL}/display/redirect">${env.JOB_BASE_NAME} - #${env.BUILD_NUMBER}</a></p>
                """
  emailext(
  subject: '$DEFAULT_SUBJECT',
  body: details,
  attachLog: true,
  compressLog: true,
  to: 'eea-edw-c-team-alerts@googlegroups.com',
  recipientProviders: [[$class: 'DevelopersRecipientProvider'], [$class: 'CulpritsRecipientProvider']]
  )
}

pipeline {
  agent {
    node { label 'docker-host' }
  }

  options {
    disableConcurrentBuilds()
    timeout(time: 45, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  environment {
    // per-build docker config, so registry logins are not written to the agent's shared ~/.docker
    DOCKER_CONFIG = "${WORKSPACE}/.docker"
    // BUILD_TAG has %2f for a / in the branch name, keep only what docker accepts in tags and names
    SAFE_BUILD_TAG = "${env.BUILD_TAG.toLowerCase().replaceAll('[^a-z0-9_.-]', '-')}"
    GIT_NAME = "eea.docker.reportek.local-converters"
    DOCKERHUB_REPO = "eeacms/reportek-local-converters"
    // the chart whose appVersion (the image tag it deploys) follows the releases of this image
    HELM_CHART = "rn-local-converters"
    // a release is a tag in this form: <major>.<minor>.<patch>, ex: 3.3.3, the same as VERSION.txt
    TAG_PATTERN = '^[0-9]+[.][0-9]+[.][0-9]+$'
    // pinned, the scan results should not change because the scanner did
    TRIVY_IMAGE = "aquasec/trivy:0.76.0"
    TEST_IMAGE = "local-converters-testing:${SAFE_BUILD_TAG}"
    GITFLOW_CONTAINER = "${SAFE_BUILD_TAG}-gitflow"
  }

  // How a release happens: bump VERSION.txt on master and create the GitHub release (and its tag) with the same
  // version. The tag is built and tested, then Release publishes <version> and latest, and Update helm chart
  // points the rn-local-converters chart to it.
  // Branches are built and tested, but not released. Tags that are not a release (ex: the old 1.0) are ignored.
  stages {

    stage('Build image') {
      when {
        expression { !env.TAG_NAME || env.TAG_NAME ==~ env.TAG_PATTERN }
      }
      steps {
        // checked before building, so a tag that cannot be released fails right away
        sh '''
          if [ -n "${TAG_NAME:-}" ] && [ "$(tr -d '[:space:]' < VERSION.txt)" != "$TAG_NAME" ]; then
            echo "VERSION.txt ($(cat VERSION.txt)) is not $TAG_NAME, the tag cannot be released"
            exit 1
          fi
        '''
        sh '''docker build --pull --no-cache --platform=linux/amd64 --label "org.opencontainers.image.revision=$GIT_COMMIT" --label "org.opencontainers.image.source=https://github.com/eea/$GIT_NAME" --label "org.opencontainers.image.version=${TAG_NAME:-$BRANCH_NAME}" -t "$TEST_IMAGE" .'''
      }
    }

    // Start the image that was just built and check that it serves, before anything is published.
    stage('Smoke test') {
      when {
        expression { !env.TAG_NAME || env.TAG_NAME ==~ env.TAG_PATTERN }
      }
      steps {
        sh '''SMOKE_PLATFORM=linux/amd64 ./test/smoke.sh "$TEST_IMAGE"'''
      }
    }

    // Trivy, on the image that was just built. Fixable HIGH and CRITICAL vulnerabilities fail the build, the ones
    // without a fix upstream are ignored. Findings can be accepted in a .trivyignore file in the root of the repository.
    // When the scan cannot run (ex: the vulnerability database cannot be downloaded) the build is marked unstable,
    // a Docker Hub or ghcr.io outage should not block a release.
    // The image is scanned from a tar file, so the Docker socket is not given to the scanner.
    stage('Scan image') {
      when {
        expression { !env.TAG_NAME || env.TAG_NAME ==~ env.TAG_PATTERN }
      }
      options {
        timeout(time: 15, unit: 'MINUTES')
      }
      steps {
        script {
          def rc = 1
          try {
            rc = sh(returnStatus: true, script: '''
              docker save -o image.tar "$TEST_IMAGE"
              # no bind mount: the agent runs in a container, so its workspace path does not exist for the docker daemon
              # Trivy refuses to run when --ignorefile names a file that does not exist
              ignore=""
              if [ -f .trivyignore ]; then ignore="--ignorefile /tmp/.trivyignore"; fi
              cid=$(docker create -v trivy-cache:/root/.cache "$TRIVY_IMAGE" image --quiet --input /tmp/image.tar --scanners vuln $ignore --severity HIGH,CRITICAL --ignore-unfixed --exit-code 10 --table-mode detailed)
              docker cp image.tar "$cid:/tmp/image.tar"
              if [ -f .trivyignore ]; then docker cp .trivyignore "$cid:/tmp/.trivyignore"; fi
              rc=0
              docker start -a "$cid" || rc=$?
              # a failed cleanup must not replace the scan result
              docker rm -v "$cid" > /dev/null || true
              exit $rc
            ''')
          } finally {
            sh(returnStatus: true, script: '''rm -f image.tar''')
          }
          if (rc == 10) {
            error "Trivy found fixable HIGH or CRITICAL vulnerabilities in the image, see the list above"
          } else if (rc != 0) {
            unstable "Trivy could not scan the image (exit code ${rc})"
          }
        }
      }
    }

    // Publish the image that was just built and tested from the tag. latest only moves to the newest release,
    // so rebuilding an old tag does not take it backwards.
    stage('Release') {
      when {
        expression { (env.TAG_NAME ?: '') ==~ env.TAG_PATTERN }
      }
      steps {
        withCredentials([usernamePassword(credentialsId: 'jekinsdockerhub', usernameVariable: 'DOCKERHUB_USER', passwordVariable: 'DOCKERHUB_PASS')]) { //betterleaks:allow
          script {
            try {
              sh '''
                set -e
                VERSION="$TAG_NAME"
                # VERSION.txt was checked in Build image
                git fetch -q --force "https://github.com/eea/$GIT_NAME.git" "refs/tags/*:refs/tags/*"
                # a tag only releases what is on master, anybody with write access can push a tag
                if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then git fetch -q --unshallow "https://github.com/eea/$GIT_NAME.git" master; else git fetch -q "https://github.com/eea/$GIT_NAME.git" master; fi
                if ! git merge-base --is-ancestor HEAD FETCH_HEAD; then
                  echo "The commit tagged $VERSION is not on master, not releasing it"
                  exit 1
                fi
                echo "Releasing $DOCKERHUB_REPO:$VERSION"
                printf '%s' "$DOCKERHUB_PASS" | docker login -u "$DOCKERHUB_USER" --password-stdin
                docker tag "$TEST_IMAGE" "$DOCKERHUB_REPO:$VERSION"
                docker push "$DOCKERHUB_REPO:$VERSION"
                NEWEST=$(git tag | grep -E "$TAG_PATTERN" | sort -V | tail -n 1)
                if [ "$NEWEST" = "$VERSION" ]; then
                  docker tag "$TEST_IMAGE" "$DOCKERHUB_REPO:latest"
                  docker push "$DOCKERHUB_REPO:latest"
                else
                  echo "$VERSION is not the newest release ($NEWEST), latest is left alone"
                fi
              '''
            } finally {
              sh '''docker logout || true'''
            }
          }
        }
      }
    }

    // Point the rn-local-converters helm chart (appVersion) to the version that was just released, and release the
    // chart the same way it is done by hand: Chart.yaml, README, docs/ package and index, pushed to helm-charts.
    // Deliberately not using gitflow's add_helm_chart_entry.sh, it also updates eea-fleet (rolls the
    // change out to every environment) and the charts depending on this one.
    // The chart is left alone when its appVersion is not older than the released one, so rebuilding an old tag
    // does not take it backwards.
    stage('Update helm chart') {
      when {
        expression { (env.TAG_NAME ?: '') ==~ env.TAG_PATTERN }
      }
      options {
        timeout(time: 15, unit: 'MINUTES')
      }
      steps {
        withCredentials([string(credentialsId: 'eea-jenkins-token', variable: 'GIT_TOKEN')]) {
          sh '''
            set -e
            docker pull eeacms/gitflow
            docker run -i --rm --name="$GITFLOW_CONTAINER-helm" -e GIT_TOKEN -e GIT_NAME="$GIT_NAME" -e DOCKERHUB_REPO="$DOCKERHUB_REPO" -e HELM_CHART="$HELM_CHART" -e VERSION="$TAG_NAME" -e GIT_AUTHOR_NAME="EEA Jenkins" -e GIT_AUTHOR_EMAIL="eea-jenkins@users.noreply.github.com" -e GIT_COMMITTER_NAME="EEA Jenkins" -e GIT_COMMITTER_EMAIL="eea-jenkins@users.noreply.github.com" --entrypoint bash eeacms/gitflow -s <<'SCRIPT'
            set -e
            . /common_functions
            git clone -q "https://eea-jenkins:$GIT_TOKEN@github.com/eea/helm-charts.git"
            cd helm-charts
            old=$(yq -r '.appVersion' "sources/$HELM_CHART/Chart.yaml")
            if [ "$(is_smaller "$old" "$VERSION")" != "True" ]; then
              echo "$HELM_CHART appVersion $old is not older than $VERSION, nothing to update"
              exit 0
            fi
            # sed, like increase_version_helm.sh does for version: yq -i would also drop the blank lines of Chart.yaml
            sed -i "s/^appVersion:.*/appVersion: \\"$VERSION\\"/" "sources/$HELM_CHART/Chart.yaml"
            [ "$(yq -r '.appVersion' "sources/$HELM_CHART/Chart.yaml")" = "$VERSION" ] || { echo "could not set appVersion in sources/$HELM_CHART/Chart.yaml"; exit 1; }
            export HELM_VERSION_TYPE=PATCH
            export HELM_UPGRADE_MESSAGE="Automated release of [$DOCKERHUB_REPO:$VERSION](https://github.com/eea/$GIT_NAME/releases)"
            export HELM_COMMIT_MESSAGE="Auto release of $DOCKERHUB_REPO:$VERSION"
            (cd "sources/$HELM_CHART" && ../../increase_version_helm.sh)
            CI=yes ./update_docs.sh "$HELM_CHART"
SCRIPT
          '''
        }
      }
    }

  }

  post {
    always {
      // the images built here are not needed once the build is over
      sh '''
        docker rmi "$TEST_IMAGE" > /dev/null 2>&1 || true
        if [ -n "${TAG_NAME:-}" ]; then
          docker rmi "$DOCKERHUB_REPO:$TAG_NAME" > /dev/null 2>&1 || true
          docker rmi "$DOCKERHUB_REPO:latest" > /dev/null 2>&1 || true
        fi
      '''
      cleanWs(cleanWhenAborted: true, cleanWhenFailure: true, cleanWhenNotBuilt: true, cleanWhenSuccess: true, cleanWhenUnstable: true, deleteDirs: true)
    }
    // a new tag is a new job without a previous build, so report every failure instead of only the changes
    failure {
      script { notifyBuild() }
    }
    unstable {
      script { notifyBuild() }
    }
    fixed {
      script { notifyBuild() }
    }
  }
}

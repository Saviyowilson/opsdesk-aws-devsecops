pipeline {
  agent any
  options {
    disableConcurrentBuilds()
    timeout(time: 25, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '10'))
  }
  triggers { pollSCM('H/5 * * * *') }
  environment {
    AWS_DEFAULT_REGION = 'us-west-2'
    AWS_PAGER = ''
  }
  stages {
    stage('Check GitHub CI') {
      steps { sh 'python3 ops/ci.py' }
    }
    stage('Build Alpine image') {
      steps {
        script {
          env.RELEASE = sh(script: 'git rev-parse --short=12 HEAD', returnStdout: true).trim() + '-' + env.BUILD_NUMBER
        }
        sh 'docker build --pull -f Dockerfile.alpine -t opsdesk:$RELEASE .'
      }
    }
    stage('Trivy HIGH and CRITICAL') {
      steps { sh '/usr/local/bin/trivy image --exit-code 1 --severity HIGH,CRITICAL opsdesk:$RELEASE' }
    }
    stage('Push to ECR') {
      steps { sh 'bash ops/push.sh' }
    }
    stage('Deploy with SSM and verify RDS page') {
      steps { sh 'python3 ops/deploy.py' }
    }
  }
}

pipeline {
    agent any

    stages {
        stage('Deploy Infrastructure & App') {
            steps {
                withCredentials([
                    usernamePassword(
                        credentialsId: 'openstack-creds',
                        usernameVariable: 'TF_VAR_app_cred_id',
                        passwordVariable: 'TF_VAR_app_cred_secret'
                    )
                ]) {
                    sh 'ansible-playbook deploy.yaml'
                }
            }
        }
    }
}
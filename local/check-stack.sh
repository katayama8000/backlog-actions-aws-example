#!/usr/bin/env bash
# Isolated AWS CLI settings. Never fall back to a cloud account.
set -euo pipefail
cd "$(dirname "$0")"
unset AWS_PROFILE AWS_SESSION_TOKEN AWS_DEFAULT_PROFILE
export AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
export AWS_EC2_METADATA_DISABLED=true AWS_PAGER="" NO_PROXY=127.0.0.1 no_proxy=127.0.0.1
localaws() { aws --endpoint-url http://127.0.0.1:24567 "$@"; }
id=$(docker run -d --rm -p 127.0.0.1:24567:4566 floci/floci@sha256:a1e100040c3930a17ac3cf475a26688bd9c11b87ddfed37a3064259312338687)
trap 'docker stop "$id" >/dev/null' EXIT
for i in {1..20}; do
  if curl -qs -o /dev/null http://127.0.0.1:24567/; then break; fi
  sleep 1
done
read -r vpc subnet < <(localaws ec2 describe-subnets --query 'Subnets[0].[VpcId,SubnetId]' --output text)
image=$(localaws ec2 describe-images --query 'Images[0].ImageId' --output text)
localaws ec2 create-key-pair --key-name pilot --query KeyName
localaws cloudformation create-stack --stack-name ci-pilot --template-body file://../aws/stack.yaml --parameters \
  ParameterKey=Vpc,ParameterValue="$vpc" ParameterKey=Subnet,ParameterValue="$subnet" \
  ParameterKey=UbuntuImage,ParameterValue="$image" ParameterKey=AdminIP,ParameterValue=192.0.2.1 ParameterKey=AdminKey,ParameterValue=pilot
for i in {1..20}; do
  state=$(localaws cloudformation describe-stacks --stack-name ci-pilot --query 'Stacks[0].StackStatus' --output text)
  [[ $state == CREATE_IN_PROGRESS ]] || break
  sleep 1
done
echo "$state"
[[ $state == CREATE_COMPLETE ]]
resources=$(localaws cloudformation list-stack-resources --stack-name ci-pilot --query 'StackResourceSummaries[?ResourceStatus==`CREATE_COMPLETE`].LogicalResourceId' --output text)
for name in Server Worker ServerGroup WorkerGroup Address; do
  grep -qw "$name" <<< "$resources"
done
localaws ec2 describe-instances --query 'Reservations[].Instances[].[InstanceId,PrivateIpAddress,SecurityGroups[].GroupName]'
localaws ec2 describe-security-groups --query 'SecurityGroups[].[GroupName,IpPermissions[].FromPort]'
echo 'Only API records were tested. Review emulator limitations:'
docker logs "$id" 2>&1 | grep -E 'without a backing container|does not apply' || true

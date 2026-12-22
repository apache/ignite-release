#!/usr/bin/env bash

chmod +x release.properties
. ./release.properties

echo "Preparing vote ${ignite_version}${rc_name}"

nexus_url="https://repository.apache.org"
server_id="apache.releases.https"
staging_plugin="org.sonatype.plugins:nexus-staging-maven-plugin:1.7.0"

# Local directory in Maven repository layout (maven/org/apache/ignite/<artifact>/<version>/<files>).
repo_dir="maven"

now=$(date +'%H%M%S')

logname="vote_2_${now}.log"

if [[ ! -d "${repo_dir}/org" ]]
then
    echo "Directory ${repo_dir}/org not found."
    exit 1
fi

#
# Step 1. Sign all artifacts locally (the whole directory is uploaded as is, so signatures must be there already).
# Key: 'gpg_key' from the environment / release.properties, otherwise the default gpg key.
#
total_cnt=$(find "${repo_dir}/org" -type f \( -name "*.jar" -o -name "*.pom" -o -name "*.xml" \) ! -name "maven-metadata*" | wc -l)

cnt=0

echo "Signing ${total_cnt} files."

while IFS='' read -r file
do
    cnt=$((cnt+1))

    if [[ -f "${file}.asc" ]]
    then
        continue
    fi

    echo "Signing ${file} (${cnt} of ${total_cnt})." >> "./${logname}"

    gpg --yes --armor --detach-sign ${gpg_key:+--local-user "${gpg_key}"} "${file}" >> "./${logname}" 2>&1 < /dev/null || {
        echo "Signing failed: ${file}. Please check log file: ${logname}."
        exit 1
    }
done < <(find "${repo_dir}/org" -type f \( -name "*.jar" -o -name "*.pom" -o -name "*.xml" \) ! -name "maven-metadata*")

#
# Step 2. Resolve staging profile id: 'staging_profile_id' from the environment / release.properties,
# otherwise looked up by name.
#
if [[ -z "${staging_profile_id}" ]]
then
    staging_profile_id=$(mvn -B ${staging_plugin}:rc-list-profiles -DnexusUrl=${nexus_url} -DserverId=${server_id} \
        | grep -w "org.apache.ignite" | sed 's/^\[INFO\] *//' | awk '{print $1}' | head -n 1)
fi

if [[ -z "${staging_profile_id}" ]]
then
    echo "Failed to resolve staging profile id. Set 'staging_profile_id' in release.properties."
    exit 1
fi

#
# Step 3. Upload the whole directory in a single batch: one Maven run creates a new staging repository
# and pushes everything into it. The repository is left open.
#
echo "Uploading ${repo_dir} to a new staging repository (profile ${staging_profile_id})."

mvn -B ${staging_plugin}:deploy-staged-repository \
    -DnexusUrl=${nexus_url} \
    -DserverId=${server_id} \
    -DrepositoryDirectory=${repo_dir} \
    -DstagingProfileId=${staging_profile_id} \
    -DstagingDescription="Apache Ignite ${ignite_version}${rc_name}" \
    -DskipStagingRepositoryClose=true >> "./${logname}" 2>&1

if [[ $? -eq 0 ]]
then
    echo "Uploaded"
else
    echo "Uploading failed. Please check log file: ${logname}."
fi

echo " "
echo "======================================================"
echo "Maven staging should be created"
echo "Please check results at"
echo "https://repository.apache.org/#stagingRepositories"
echo "Don't forget to close staging with proper comment"

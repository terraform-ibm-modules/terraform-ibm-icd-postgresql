// Tests in this file are run in the PR pipeline
package test

import (
	"context"
	"fmt"
	"log"
	"os"
	"sort"
	"strconv"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/gruntwork-io/terratest/modules/files"
	"github.com/gruntwork-io/terratest/modules/logger"
	"github.com/gruntwork-io/terratest/modules/random"
	"github.com/gruntwork-io/terratest/modules/terraform"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"github.com/terraform-ibm-modules/ibmcloud-terratest-wrapper/cloudinfo"
	"github.com/terraform-ibm-modules/ibmcloud-terratest-wrapper/common"
	"github.com/terraform-ibm-modules/ibmcloud-terratest-wrapper/testhelper"
	"github.com/terraform-ibm-modules/ibmcloud-terratest-wrapper/testschematic"
)

const fullyConfigurableSolutionTerraformDir = "solutions/fully-configurable"
const fullyConfigurableGen2SolutionTerraformDir = "solutions/fully-configurable-gen2"

const icdType = "postgresql"
const icdShortType = "pg"

// Use existing resource group
const resourceGroup = "geretain-test-postgres"

// Restricting due to limited availability of BYOK in certain regions
const regionSelectionPath = "../common-dev-assets/common-go-assets/icd-region-prefs.yaml"

// Define a struct with fields that match the structure of the YAML data
const yamlLocation = "../common-dev-assets/common-go-assets/common-permanent-resources.yaml"

var permanentResources map[string]interface{}

var sharedInfoSvc *cloudinfo.CloudInfoService
var validICDRegions = []string{
	"eu-de",
	"us-south",
}

func GetLatestAndOldestVersions(icdAvailableVersions []string) (string, string) {

	if len(icdAvailableVersions) == 0 {
		log.Fatal("No available ICD versions found")
	}

	sort.Slice(icdAvailableVersions, func(i, j int) bool {
		partsI := strings.Split(icdAvailableVersions[i], ".")
		partsJ := strings.Split(icdAvailableVersions[j], ".")

		majorI, _ := strconv.Atoi(partsI[0])
		majorJ, _ := strconv.Atoi(partsJ[0])

		if majorI != majorJ {
			return majorI < majorJ
		}

		minorI := 0
		minorJ := 0

		if len(partsI) >= 2 {
			minorI, _ = strconv.Atoi(partsI[1])
		}
		if len(partsJ) >= 2 {
			minorJ, _ = strconv.Atoi(partsJ[1])
		}
		return minorI < minorJ
	})

	fmt.Println("version list is ", icdAvailableVersions)
	latestVersion := icdAvailableVersions[len(icdAvailableVersions)-1]
	oldestVersion := icdAvailableVersions[0]

	return latestVersion, oldestVersion

}

func GetRegionVersions(region string) (string, string) {

	icdRegion := region
	if region == "ca-mon" {
		icdRegion = "ca-tor"
	}

	cloudInfoSvc, err := cloudinfo.NewCloudInfoServiceFromEnv("TF_VAR_ibmcloud_api_key", cloudinfo.CloudInfoServiceOptions{
		IcdRegion: icdRegion,
	})

	if err != nil {
		log.Fatal(err)
	}

	icdAvailableVersions, err := cloudInfoSvc.GetAvailableIcdVersions(icdType)

	if err != nil {
		log.Fatal(err)
	}

	return GetLatestAndOldestVersions(icdAvailableVersions)
}

func GetVersionsGen2(region string, plan string) (string, string) {

	cloudInfoSvc, err := cloudinfo.NewCloudInfoServiceFromEnv("TF_VAR_ibmcloud_api_key", cloudinfo.CloudInfoServiceOptions{})

	if err != nil {
		log.Fatal(err)
	}

	icdAvailableVersions, err := cloudInfoSvc.GetAvailableIcdVersionsGen2("databases-for-postgresql", plan, region) // this function takes service, plan and region as arguments in this specific order

	if err != nil {
		log.Fatal(err)
	}

	return GetLatestAndOldestVersions(icdAvailableVersions)
}

func TestRunBasicGen2Example(t *testing.T) {
	t.Parallel()

	latestVersion, _ := GetVersionsGen2("ca-tor", "standard-gen2")
	fmt.Println("Latest version is ", latestVersion)

	// ResourceGroup is intentionally not set so a unique group is created per run for this test.
	// Independent backup policies may not be destroyed on failure, causing conflicts on re-runs within the same group.
	options := testhelper.TestOptionsDefaultWithVars(&testhelper.TestOptions{
		Testing:            t,
		TerraformDir:       "examples/basic",
		Prefix:             "pg-gen2",
		BestRegionYAMLPath: regionSelectionPath,
		TerraformVars: map[string]interface{}{
			"region":             "ca-tor",
			"plan":               "standard-gen2",
			"postgresql_version": latestVersion,
			"service_endpoints":  "private",
		},
		CloudInfoService: sharedInfoSvc,
	})

	output, err := options.RunTestConsistency()
	assert.Nil(t, err, "This should not have errored")
	assert.NotNil(t, output, "Expected some output")
}

// TestMain will be run before any parallel tests, used to read data from yaml for use with tests
func TestMain(m *testing.M) {
	var err error
	sharedInfoSvc, err = cloudinfo.NewCloudInfoServiceFromEnv("TF_VAR_ibmcloud_api_key", cloudinfo.CloudInfoServiceOptions{})
	if err != nil {
		log.Fatal(err)
	}

	permanentResources, err = common.LoadMapFromYaml(yamlLocation)
	if err != nil {
		log.Fatal(err)
	}

	os.Exit(m.Run())
}

func TestRunExistingInstance(t *testing.T) {
	t.Parallel()
	prefix := fmt.Sprintf("%s-t-%s", icdShortType, strings.ToLower(random.UniqueID()))
	realTerraformDir := ".."
	tempTerraformDir, _ := files.CopyTerraformFolderToTemp(realTerraformDir, fmt.Sprintf(prefix+"-%s", strings.ToLower(random.UniqueID())))

	// Verify ibmcloud_api_key variable is set
	checkVariable := "TF_VAR_ibmcloud_api_key"
	val, present := os.LookupEnv(checkVariable)
	require.True(t, present, checkVariable+" environment variable not set")
	require.NotEqual(t, "", val, checkVariable+" environment variable is empty")

	logger.Log(t, "Tempdir: ", tempTerraformDir)

	region := validICDRegions[common.CryptoIntn(len(validICDRegions))]
	_, oldestVersion := GetRegionVersions(region)
	existingTerraformOptions := terraform.WithDefaultRetryableErrors(t, &terraform.Options{
		TerraformDir: tempTerraformDir + "/examples/basic",
		Vars: map[string]interface{}{
			"prefix":             prefix,
			"region":             region,
			"postgresql_version": oldestVersion,
			"service_endpoints":  "public-and-private",
		},
		// Set Upgrade to true to ensure latest version of providers and modules are used by terratest.
		// This is the same as setting the -upgrade=true flag with terraform.
		Upgrade: true,
	})

	terraform.WorkspaceSelectOrNewContext(t, context.Background(), existingTerraformOptions, prefix)
	_, existErr := terraform.InitAndApplyContextE(t, context.Background(), existingTerraformOptions)
	if existErr != nil {
		assert.True(t, existErr == nil, "Init and Apply of temp existing resource failed")
	} else {
		logger.Log(t, " existing_postgresql_instance_crn: ", terraform.OutputContext(t, context.Background(), existingTerraformOptions, "postgresql_crn"))
		options := testschematic.TestSchematicOptionsDefault(&testschematic.TestSchematicOptions{
			Testing: t,
			TarIncludePatterns: []string{
				"*.tf",
				fullyConfigurableSolutionTerraformDir + "/*.tf",
			},
			TemplateFolder:         fullyConfigurableSolutionTerraformDir,
			BestRegionYAMLPath:     regionSelectionPath,
			Prefix:                 fmt.Sprintf("%s-ex", icdShortType),
			ResourceGroup:          resourceGroup,
			DeleteWorkspaceOnFail:  false,
			WaitJobCompleteMinutes: 60,
		})

		options.TerraformVars = []testschematic.TestSchematicTerraformVar{
			{Name: "prefix", Value: options.Prefix, DataType: "string"},
			{Name: "ibmcloud_api_key", Value: options.RequiredEnvironmentVars["TF_VAR_ibmcloud_api_key"], DataType: "string", Secure: true},
			{Name: "existing_postgresql_instance_crn", Value: terraform.OutputContext(t, context.Background(), existingTerraformOptions, "postgresql_crn"), DataType: "string"},
			{Name: "existing_resource_group_name", Value: resourceGroup, DataType: "string"},
			{Name: "deletion_protection", Value: false, DataType: "bool"},
			{Name: "region", Value: region, DataType: "string"},
			{Name: "provider_visibility", Value: "public", DataType: "string"},
		}
		err := options.RunSchematicTest()
		assert.Nil(t, err, "This should not have errored")

	}
	envVal, _ := os.LookupEnv("DO_NOT_DESTROY_ON_FAILURE")
	// Destroy the temporary existing resources if required
	if t.Failed() && strings.ToLower(envVal) == "true" {
		fmt.Println("Terratest failed. Debug the test and delete resources manually.")
	} else {
		logger.Log(t, "START: Destroy (existing resources)")
		terraform.DestroyContext(t, context.Background(), existingTerraformOptions)
		terraform.WorkspaceDeleteContext(t, context.Background(), existingTerraformOptions, prefix)
		logger.Log(t, "END: Destroy (existing resources)")
	}
}

func generateUniqueResourceGroupName(baseName string) string {
	id := uuid.New().String()[:8] // Shorten UUID for readability
	return fmt.Sprintf("%s-%s", baseName, id)
}

func TestRunRestoredDBGen2Example(t *testing.T) {
	t.Parallel()
	// ResourceGroup is intentionally not set so a unique group is created per run for this test.
	// Independent backup policies may not be destroyed on failure, causing conflicts on re-runs within the same group.
	options := testhelper.TestOptionsDefaultWithVars(&testhelper.TestOptions{
		Testing:      t,
		TerraformDir: "examples/backup",
		Prefix:       "g2-restored",
		TerraformVars: map[string]interface{}{
			"plan":                  "standard-gen2",
			"disk_mb":               permanentResources["postgresqlGen2DiskMb"],
			"postgresql_version":    permanentResources["postgresqlGen2Version"],
			"region":                permanentResources["postgresqlGen2Region"],
			"existing_database_crn": permanentResources["postgresqlGen2Crn"],
		},
		CloudInfoService: sharedInfoSvc,
	})

	output, err := options.RunTestConsistency()
	assert.Nil(t, err, "This should not have errored")
	assert.NotNil(t, output, "Expected some output")
}

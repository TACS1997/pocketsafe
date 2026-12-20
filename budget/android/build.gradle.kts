allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Older plugins (pinned by Cashew) don't declare a namespace, which today's Android Gradle Plugin requires:
// take it from the plugin's own AndroidManifest package.
subprojects {
    plugins.withId("com.android.library") {
        extensions.configure<com.android.build.gradle.LibraryExtension> {
            if (namespace == null) {
                val manifest = file("src/main/AndroidManifest.xml")
                namespace = Regex("""package="([^"]+)"""").find(if (manifest.exists()) manifest.readText() else "")?.groupValues?.get(1)
                    ?: project.group.toString()
            }
            // Old plugins target Java 8, newer Kotlin code can't be inlined into that: build every plugin for 17.
            compileOptions {
                sourceCompatibility = JavaVersion.VERSION_17
                targetCompatibility = JavaVersion.VERSION_17
            }
        }
    }
    // What today's AndroidX libraries require; set after the plugin's own build file (which sets an older one).
    afterEvaluate { extensions.findByType<com.android.build.gradle.LibraryExtension>()?.compileSdk = 37 }
    tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
        compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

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
subprojects {
    project.evaluationDependsOn(":app")
}

// Ajustes de compatibilidade para plugins com AGP 9 / JDK 21+:
// 1) camera_android_camerax precisa de concurrent-futures no classpath do javac (camera-core 1.5.x).
// 2) opencv_dart fixa compileSdk 33, abaixo do minimo exigido pelo androidx (34+).
subprojects {
    plugins.withId("com.android.library") {
        if (project.name == "camera_android_camerax") {
            dependencies {
                add("implementation", "androidx.concurrent:concurrent-futures:1.2.0")
            }
        }
        if (project.name == "opencv_dart") {
            extensions
                .findByType(com.android.build.api.variant.LibraryAndroidComponentsExtension::class.java)
                ?.finalizeDsl { extension ->
                    extension.compileSdk = 36
                }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

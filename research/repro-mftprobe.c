/* mftprobe: what output types does Wine's H.264 decoder MFT offer, with and
 * without a DXGI device manager? */
#define COBJMACROS
#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mftransform.h>
#include <mferror.h>
#include <d3d11.h>
#include <stdio.h>

static const GUID CLSID_H264_DECODER =
    {0x62ce7e72,0x4c71,0x4d20,{0xb1,0x5d,0x45,0x28,0x31,0xa8,0x7d,0x9d}};

static const char *sub_name(REFGUID g)
{
    static char buf[64];
    if (IsEqualGUID(g, &MFVideoFormat_NV12)) return "NV12";
    if (IsEqualGUID(g, &MFVideoFormat_YV12)) return "YV12";
    if (IsEqualGUID(g, &MFVideoFormat_I420)) return "I420";
    if (IsEqualGUID(g, &MFVideoFormat_IYUV)) return "IYUV";
    if (IsEqualGUID(g, &MFVideoFormat_YUY2)) return "YUY2";
    if (IsEqualGUID(g, &MFVideoFormat_RGB32)) return "RGB32";
    if (IsEqualGUID(g, &MFVideoFormat_ARGB32)) return "ARGB32";
    if (IsEqualGUID(g, &MFVideoFormat_RGB24)) return "RGB24";
    wsprintfA(buf, "%08lx-%04x", g->Data1, g->Data2);
    return buf;
}

static void list_types(IMFTransform *mft, const char *tag)
{
    printf("---- output types (%s) ----\n", tag);
    for (DWORD i = 0; i < 8; i++) {
        IMFMediaType *t = NULL;
        HRESULT hr = IMFTransform_GetOutputAvailableType(mft, 0, i, &t);
        if (FAILED(hr)) { printf("  index %lu: hr=0x%08lX\n", (unsigned long)i, (unsigned long)hr); break; }
        GUID sub;
        IMFMediaType_GetGUID(t, &MF_MT_SUBTYPE, &sub);
        printf("  index %lu: %s\n", (unsigned long)i, sub_name(&sub));
        IMFMediaType_Release(t);
    }
}

int main(void)
{
    HRESULT hr;
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    MFStartup(MF_VERSION, MFSTARTUP_FULL);

    IMFTransform *mft = NULL;
    hr = CoCreateInstance(&CLSID_H264_DECODER, NULL, CLSCTX_INPROC_SERVER, &IID_IMFTransform, (void **)&mft);
    printf("CoCreateInstance(H264 MFT) hr=0x%08lX\n", (unsigned long)hr);
    if (FAILED(hr)) return 1;

    IMFMediaType *in = NULL;
    MFCreateMediaType(&in);
    IMFMediaType_SetGUID(in, &MF_MT_MAJOR_TYPE, &MFMediaType_Video);
    IMFMediaType_SetGUID(in, &MF_MT_SUBTYPE, &MFVideoFormat_H264);
    IMFMediaType_SetUINT64(in, &MF_MT_FRAME_SIZE, ((UINT64)1920 << 32) | 1080);
    IMFMediaType_SetUINT32(in, &MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    hr = IMFTransform_SetInputType(mft, 0, in, 0);
    printf("SetInputType(H264 1920x1080) hr=0x%08lX\n", (unsigned long)hr);

    list_types(mft, "no D3D manager");

    /* pick the first offered output type and set it */
    {
        IMFMediaType *ot = NULL;
        HRESULT h2 = IMFTransform_GetOutputAvailableType(mft, 0, 0, &ot);
        if (SUCCEEDED(h2)) {
            GUID sub; IMFMediaType_GetGUID(ot, &MF_MT_SUBTYPE, &sub);
            h2 = IMFTransform_SetOutputType(mft, 0, ot, 0);
            printf("SetOutputType(%s) hr=0x%08lX\n", sub_name(&sub), (unsigned long)h2);
            IMFMediaType_Release(ot);
            IMFMediaType *cur = NULL;
            if (SUCCEEDED(IMFTransform_GetOutputCurrentType(mft, 0, &cur)) && cur) {
                GUID s2; IMFMediaType_GetGUID(cur, &MF_MT_SUBTYPE, &s2);
                printf("GetOutputCurrentType = %s\n", sub_name(&s2));
                IMFMediaType_Release(cur);
            }
        }
    }

    /* now set a DXGI device manager, like the game does */
    ID3D11Device *dev = NULL;
    D3D_FEATURE_LEVEL lvl = 0;
    hr = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, 0, NULL, 0,
                           D3D11_SDK_VERSION, &dev, &lvl, NULL);
    printf("D3D11CreateDevice hr=0x%08lX dev=%p\n", (unsigned long)hr, (void *)dev);

    if (SUCCEEDED(hr) && dev) {
        IMFDXGIDeviceManager *mgr = NULL;
        UINT token = 0;
        hr = MFCreateDXGIDeviceManager(&token, &mgr);
        printf("MFCreateDXGIDeviceManager hr=0x%08lX token=%u\n", (unsigned long)hr, token);
        if (SUCCEEDED(hr)) {
            hr = IMFDXGIDeviceManager_ResetDevice(mgr, (IUnknown *)dev, token);
            printf("ResetDevice hr=0x%08lX\n", (unsigned long)hr);
            hr = IMFTransform_ProcessMessage(mft, MFT_MESSAGE_SET_D3D_MANAGER, (ULONG_PTR)mgr);
            printf("ProcessMessage(SET_D3D_MANAGER) hr=0x%08lX\n", (unsigned long)hr);
            list_types(mft, "with D3D manager");
            IMFDXGIDeviceManager_Release(mgr);
        }
        ID3D11Device_Release(dev);
    }

    IMFTransform_Release(mft);
    IMFMediaType_Release(in);
    MFShutdown();
    return 0;
}

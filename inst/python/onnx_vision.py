#!/usr/bin/env python3
"""
ONNX Vision Module for MaiAgent R Core

Provides local UI element detection using ONNX Runtime.
"""

import os
import sys
import json
from typing import List, Dict, Any, Optional

try:
    import numpy as np
    import onnxruntime as ort
    from PIL import Image
except ImportError as e:
    print(f"Missing dependency: {e}", file=sys.stderr)
    sys.exit(1)


class ONNXVisionDetector:
    """ONNX-based UI element detector."""
    
    def __init__(self, model_path: str = "models/ui_detector.onnx"):
        """
        Initialize the detector.
        
        Args:
            model_path: Path to the ONNX model file
        """
        self.model_path = model_path
        self.session = None
        self.input_name = None
        self.input_shape = None
        
        if os.path.exists(model_path):
            self.load_model(model_path)
        else:
            print(f"Model not found: {model_path}", file=sys.stderr)
    
    def load_model(self, model_path: str):
        """Load ONNX model."""
        try:
            # Create session with optimizations
            sess_options = ort.SessionOptions()
            sess_options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
            
            # Try to use NNAPI on Android
            providers = ['CPUExecutionProvider']
            try:
                providers.insert(0, 'NNAPIExecutionProvider')
            except:
                pass
            
            self.session = ort.InferenceSession(model_path, sess_options, providers=providers)
            
            # Get input info
            input_info = self.session.get_inputs()[0]
            self.input_name = input_info.name
            self.input_shape = input_info.shape
            
            print(f"Model loaded: {model_path}")
            print(f"Input: {self.input_name}, Shape: {self.input_shape}")
            
        except Exception as e:
            print(f"Failed to load model: {e}", file=sys.stderr)
            self.session = None
    
    def preprocess(self, image_path: str, target_size: int = 640) -> tuple:
        """
        Preprocess image for inference.
        
        Args:
            image_path: Path to input image
            target_size: Target size for resizing
            
        Returns:
            Tuple of (preprocessed tensor, original size)
        """
        # Load image
        img = Image.open(image_path).convert('RGB')
        original_size = img.size  # (width, height)
        
        # Resize
        img_resized = img.resize((target_size, target_size))
        
        # Convert to numpy array and normalize
        img_array = np.array(img_resized).astype(np.float32) / 255.0
        
        # Convert to NCHW format
        img_nchw = np.transpose(img_array, (2, 0, 1))
        
        # Add batch dimension
        img_batch = np.expand_dims(img_nchw, 0)
        
        return img_batch, original_size
    
    def detect(self, image_path: str, confidence_threshold: float = 0.5) -> Dict[str, Any]:
        """
        Detect UI elements in image.
        
        Args:
            image_path: Path to input image
            confidence_threshold: Minimum confidence for detections
            
        Returns:
            Dictionary with detection results
        """
        if self.session is None:
            return {
                "success": False,
                "error": "Model not loaded",
                "elements": [],
                "count": 0
            }
        
        try:
            # Preprocess
            input_tensor, original_size = self.preprocess(image_path)
            
            # Run inference
            outputs = self.session.run(None, {self.input_name: input_tensor})
            
            # Postprocess
            elements = self.postprocess(outputs, original_size, confidence_threshold)
            
            return {
                "success": True,
                "elements": elements,
                "count": len(elements),
                "confidence": np.mean([e["confidence"] for e in elements]) if elements else 0.0
            }
            
        except Exception as e:
            return {
                "success": False,
                "error": str(e),
                "elements": [],
                "count": 0
            }
    
    def postprocess(self, outputs: list, original_size: tuple, 
                    confidence_threshold: float) -> List[Dict]:
        """
        Postprocess model outputs.
        
        Args:
            outputs: Model outputs
            original_size: Original image size (width, height)
            confidence_threshold: Minimum confidence
            
        Returns:
            List of detected elements
        """
        elements = []
        
        # Handle different output formats
        # Format 1: [boxes, scores, classes]
        # Format 2: [detections] with shape [N, 6] (x1, y1, x2, y2, conf, class)
        
        if len(outputs) >= 1:
            output = outputs[0]  # Primary output
            
            # Assume YOLO-like format [N, 6]
            if len(output.shape) == 3:
                output = output[0]  # Remove batch dimension
            
            orig_w, orig_h = original_size
            
            for i, det in enumerate(output):
                if len(det) >= 5:
                    # x1, y1, x2, y2, confidence
                    x1, y1, x2, y2 = det[:4]
                    confidence = float(det[4]) if len(det) > 4 else 0.5
                    
                    if confidence < confidence_threshold:
                        continue
                    
                    # Scale to original size
                    scale_x = orig_w / self.input_shape[2] if self.input_shape else orig_w / 640
                    scale_y = orig_h / self.input_shape[3] if self.input_shape else orig_h / 640
                    
                    x1 = float(x1 * scale_x)
                    y1 = float(y1 * scale_y)
                    x2 = float(x2 * scale_x)
                    y2 = float(y2 * scale_y)
                    
                    elements.append({
                        "id": i + 1,
                        "class": "ui_element",
                        "bbox": {
                            "x1": x1,
                            "y1": y1,
                            "x2": x2,
                            "y2": y2
                        },
                        "center": {
                            "x": (x1 + x2) / 2,
                            "y": (y1 + y2) / 2
                        },
                        "width": x2 - x1,
                        "height": y2 - y1,
                        "confidence": confidence
                    })
        
        return elements


# Global detector instance
_detector = None


def load_model(model_path: str):
    """Load the detection model."""
    global _detector
    _detector = ONNXVisionDetector(model_path)
    return _detector.session is not None


def detect(image_path: str, confidence_threshold: float = 0.5) -> Dict:
    """
    Detect UI elements in an image.
    
    Args:
        image_path: Path to input image
        confidence_threshold: Minimum confidence threshold
        
    Returns:
        Dictionary with detection results
    """
    global _detector
    
    if _detector is None:
        return {
            "success": False,
            "error": "Model not loaded. Call load_model() first.",
            "elements": [],
            "count": 0
        }
    
    return _detector.detect(image_path, confidence_threshold)


def ocr(image_path: str) -> Dict:
    """
    Perform OCR on an image (placeholder).
    
    Args:
        image_path: Path to input image
        
    Returns:
        Dictionary with OCR results
    """
    # Placeholder - implement with Tesseract or other OCR
    return {
        "success": True,
        "texts": [],
        "confidence": 0.0
    }


if __name__ == "__main__":
    # Test the module
    if len(sys.argv) < 2:
        print("Usage: python onnx_vision.py <image_path> [model_path]")
        sys.exit(1)
    
    image_path = sys.argv[1]
    model_path = sys.argv[2] if len(sys.argv) > 2 else "models/ui_detector.onnx"
    
    load_model(model_path)
    result = detect(image_path)
    
    print(json.dumps(result, indent=2))
